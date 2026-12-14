import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/family/family_service.dart';

http.Response _json(Object? body, {int status = 200}) =>
    http.Response(jsonEncode(body), status, headers: {'content-type': 'application/json'});

/// PostgREST answers an object when the client asks for one (.single/.maybeSingle), else an array.
http.Response _rows(http.Request r, List<Map<String, dynamic>> data) {
  final single = (r.headers['Accept'] ?? '').contains('vnd.pgrst.object');
  if (!single) return _json(data);
  if (data.length == 1) return _json(data.first);
  return _json({
    'code': 'PGRST116',
    'message': 'JSON object requested, multiple (or no) rows returned',
    'details': 'Results contain ${data.length} rows, application/vnd.pgrst.object+json requires 1 row',
    'hint': null,
  }, status: 406);
}

late List<http.Request> sent;
http.Response Function(http.Request) rest = (r) => _json([]);

const _hostCtx = {
  'id': 'g1',
  'name': 'Nhà A',
  'host_id': 'host-1',
  'role': 'HOST',
  'capacity': 6,
  'member_count': 2,
};

const _memberRow = {
  'rel_id': 'r1',
  'caregiver_id': 'host-1',
  'patient_id': 'p1',
  'relationship': 'Con',
  'can_edit': true,
  'created_at': '2026-12-01T00:00:00Z',
  'locked': false,
  'group_id': 'g1',
  'patient_email': 'p@t',
  'patient_full_name': 'Bé An',
  'patient_avatar_url': null,
};

/// Router for the family RPCs / tables used by loadMyFamily and loadJoinedGroup.
http.Response Function(http.Request) _family({
  Object? ctx = _hostCtx,
  List<Map<String, dynamic>> members = const [_memberRow],
  List<Map<String, dynamic>> deputies = const [],
  List<Map<String, dynamic>> sections = const [],
  List<Map<String, dynamic>> relRows = const [],
}) {
  return (r) {
    final p = r.url.path;
    if (p.endsWith('/rpc/my_family_context')) return _json(ctx);
    if (p.endsWith('/rpc/get_family_group_members')) return _json(members);
    if (p.endsWith('/rpc/family_deputies')) return _json(deputies);
    if (p.endsWith('/rpc/family_member_sections')) return _json(sections);
    if (p.endsWith('/family_relationships')) return _json(relRows);
    return _json([]);
  };
}

const _joinedRel = {
  'id': 'r1',
  'caregiver_id': 'host-1',
  'patient_id': 'host-1',
  'relationship': 'Con',
  'can_edit': false,
  'created_at': '2026-12-01T00:00:00Z',
  'caregiver': {
    'id': 'host-1',
    'email': 'h@test',
    'full_name': 'Chủ nhóm',
    'role': 'USER',
    'avatar_url': null,
    'created_at': '2026-01-01T00:00:00Z',
    'updated_at': '2026-01-01T00:00:00Z',
  },
  'group': {'name': 'Nhà A'},
};

void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
      url: 'https://example.supabase.co',
      publishableKey: 'key',
      httpClient: MockClient((req) async {
        if (req.url.path == '/auth/v1/token') {
          return _json({
            'access_token': 'tok',
            'refresh_token': 'ref',
            'expires_in': 3600,
            'token_type': 'bearer',
            'user': {'id': 'host-1', 'app_metadata': {}, 'user_metadata': {}},
          });
        }
        if (req.url.path == '/auth/v1/logout') return http.Response('', 204);
        sent.add(req);
        final res = rest(req);
        // postgrest reads response.request!.method, so the mock must attach the request.
        return http.Response.bytes(res.bodyBytes, res.statusCode, headers: res.headers, request: req);
      }),
      authOptions: const FlutterAuthClientOptions(detectSessionInUri: false, localStorage: EmptyLocalStorage()),
    );
    await Supabase.instance.client.auth.signInWithPassword(email: 'h@test', password: 'x');
  });
  setUp(() {
    sent = [];
    rest = (r) => _json([]);
    resetFamilyContext();
  });

  const inviteRow = {
    'id': 'inv-9',
    'caregiver_id': 'host-1',
    'token': 'DFOI-ABCDEFGHIJ',
    'status': 'pending',
    'expires_at': '2099-01-01T00:00:00Z',
    'created_at': '2026-12-08T00:00:00Z',
  };

  group('F34 revokeInvite', () {
    test('N: revokes a pending invite with a soft update, never a DELETE', () async {
      rest = (r) => _rows(r, [
            {'id': 'inv-1'}
          ]);
      await revokeInvite('inv-1');
      final r = sent.single;
      expect(r.method, 'PATCH');
      expect(r.url.queryParameters['id'], 'eq.inv-1');
      expect(r.url.queryParameters['status'], 'eq.pending');
      expect(jsonDecode(r.body), {'status': 'revoked'});
    });
    test('A: nothing matched (used / expired / not yours) -> INVITE_INVALID', () async {
      rest = (r) => _rows(r, []);
      expect(() => revokeInvite('inv-used'),
          throwsA(isA<PostgrestException>().having((e) => e.message, 'message', 'INVITE_INVALID')));
    });
    test('A: RLS refusal propagates as PostgrestException', () async {
      rest = (r) => _json({'code': '42501', 'message': 'permission denied'}, status: 403);
      expect(() => revokeInvite('inv-1'), throwsA(isA<PostgrestException>()));
    });
    test('B: empty id still filters on status=pending and throws', () async {
      rest = (r) => _rows(r, []);
      await expectLater(revokeInvite(''), throwsA(isA<PostgrestException>()));
      expect(sent.single.url.queryParameters['status'], 'eq.pending');
    });
    test('B: id with PostgREST operators is sent as a literal eq filter', () async {
      rest = (r) => _rows(r, []);
      await expectLater(revokeInvite('a,b)'), throwsA(isA<PostgrestException>()));
      expect(sent.single.url.queryParameters['id'], 'eq.a,b)');
    });
  });

  group('F33 createInvite', () {
    test('N: host inserts a 24h DFOI-token invite for the group', () async {
      rest = (r) => r.url.path.endsWith('/rpc/my_family_context') ? _json(_hostCtx) : _rows(r, [inviteRow]);
      final inv = await createInvite();
      final ins = sent.singleWhere((r) => r.url.path.endsWith('/family_invites'));
      final body = jsonDecode(ins.body) as Map<String, dynamic>;
      expect(body['group_id'], 'g1');
      expect(body['caregiver_id'], 'host-1');
      expect(RegExp(r'^DFOI-[A-Z0-9]{10}$').hasMatch(body['token'] as String), isTrue);
      final hours = DateTime.parse(body['expires_at'] as String).difference(DateTime.now().toUtc()).inHours;
      expect(hours, inInclusiveRange(23, 24));
      expect(inv.token, 'DFOI-ABCDEFGHIJ');
    });
    test('A: not a host nor deputy -> inviteForbiddenText', () async {
      rest = (r) => _json({..._hostCtx, 'role': 'MEMBER'});
      expect(createInvite, throwsA(isA<Exception>().having((e) => '$e', 'msg', contains(inviteForbiddenText))));
    });
    test('A: no group at all -> inviteForbiddenText', () async {
      rest = (r) => _json(null);
      expect(createInvite, throwsA(isA<Exception>().having((e) => '$e', 'msg', contains(inviteForbiddenText))));
    });
    test('B: group already at capacity (6/6) -> GROUP_FULL and nothing inserted', () async {
      rest = (r) => _json({..._hostCtx, 'member_count': 6});
      await expectLater(createInvite(), throwsA(isA<PostgrestException>().having((e) => e.message, 'm', 'GROUP_FULL')));
      expect(sent.where((r) => r.url.path.endsWith('/family_invites')), isEmpty);
    });
    test('B: deputy uses the create_family_invite_code RPC, not a table insert', () async {
      rest = (r) => r.url.path.endsWith('/rpc/my_family_context')
          ? _json({..._hostCtx, 'role': 'MEMBER', 'is_deputy': true})
          : _json(inviteRow);
      await createInvite();
      expect(sent.any((r) => r.url.path.endsWith('/rpc/create_family_invite_code')), isTrue);
      expect(sent.any((r) => r.url.path.endsWith('/family_invites')), isFalse);
    });
  });

  group('F32 getActiveInvite', () {
    test('N: newest pending, unexpired, code/QR invite of the group', () async {
      rest = (r) => _rows(r, [inviteRow]);
      final inv = await getActiveInvite(groupId: 'g1');
      final q = sent.single.url.queryParameters;
      expect(q['status'], 'eq.pending');
      expect(q['invitee_id'], 'is.null');
      expect(q['group_id'], 'eq.g1');
      expect(q['expires_at'], startsWith('gt.'));
      expect(q['order'], 'created_at.desc.nullslast');
      expect(inv!.id, 'inv-9');
    });
    test('A: nothing active -> null', () async {
      rest = (r) => _rows(r, []);
      expect(await getActiveInvite(groupId: 'g1'), isNull);
    });
    test('B: without a group id falls back to the caller as caregiver', () async {
      rest = (r) => _rows(r, []);
      await getActiveInvite();
      expect(sent.single.url.queryParameters['caregiver_id'], 'eq.host-1');
    });
    test('B: uses the selected group when no explicit id is given', () async {
      rest = (r) => _rows(r, []);
      selectedGroupId = 'g7';
      await getActiveInvite();
      expect(sent.single.url.queryParameters['group_id'], 'eq.g7');
    });
    test('A: server error propagates', () async {
      rest = (r) => _json({'code': '42501', 'message': 'denied'}, status: 403);
      expect(() => getActiveInvite(groupId: 'g1'), throwsA(isA<PostgrestException>()));
    });
  });

  group('F35 acceptInvite', () {
    test('N: calls accept_family_invite with the token and a trimmed relationship', () async {
      rest = (r) => _json(null);
      await acceptInvite('DFOI-ABCDEFGHIJ', '  Con  ');
      final r = sent.single;
      expect(r.url.path, endsWith('/rpc/accept_family_invite'));
      expect(jsonDecode(r.body), {'invite_token': 'DFOI-ABCDEFGHIJ', 'patient_relationship': 'Con'});
    });
    test('A: ALREADY_IN_GROUP from the server surfaces as PostgrestException', () async {
      rest = (r) => _json({'code': 'P0001', 'message': 'ALREADY_IN_GROUP'}, status: 400);
      expect(() => acceptInvite('t', 'Con'),
          throwsA(isA<PostgrestException>().having((e) => e.message, 'm', 'ALREADY_IN_GROUP')));
    });
    test('A: INVITE_INVALID (revoked / expired token)', () async {
      rest = (r) => _json({'code': 'P0001', 'message': 'INVITE_INVALID'}, status: 400);
      expect(() => acceptInvite('t', 'Con'), throwsA(isA<PostgrestException>()));
    });
    test('B: blank relationship is sent as an empty string, not null', () async {
      rest = (r) => _json(null);
      await acceptInvite('t', '   ');
      expect((jsonDecode(sent.single.body) as Map)['patient_relationship'], '');
    });
    test('B: a successful join announces a membership change', () async {
      rest = (r) => _json(null);
      var changes = 0;
      final sub = familyChanges.listen((_) => changes++);
      await acceptInvite('t', 'Con');
      await sub.cancel();
      expect(changes, 1);
    });
  });

  group('F28 removeFamilyMember', () {
    test('N: deletes the row and reports a membership change', () async {
      rest = (r) => _json([
            {'id': 'rel-1'}
          ]);
      var changes = 0;
      final sub = familyChanges.listen((_) => changes++);
      await removeFamilyMember('rel-1');
      await sub.cancel();
      expect(sent.single.method, 'DELETE');
      expect(sent.single.url.queryParameters['id'], 'eq.rel-1');
      expect(changes, 1);
    });
    test('A: RLS deleted nothing -> Exception, no change event', () async {
      rest = (r) => _json([]);
      var changes = 0;
      final sub = familyChanges.listen((_) => changes++);
      await expectLater(removeFamilyMember('rel-x'), throwsException);
      await sub.cancel();
      expect(changes, 0);
    });
    test('A: server error propagates', () async {
      rest = (r) => _json({'code': '42501', 'message': 'denied'}, status: 403);
      expect(() => removeFamilyMember('rel-1'), throwsA(isA<PostgrestException>()));
    });
    test('B: leaving a group (requestLeaveFamilyMember) is the same delete', () async {
      rest = (r) => _json([
            {'id': 'rel-1'}
          ]);
      await requestLeaveFamilyMember('rel-1');
      expect(sent.single.method, 'DELETE');
    });
    test('B: empty id is still filtered, never an unscoped delete', () async {
      rest = (r) => _json([]);
      await expectLater(removeFamilyMember(''), throwsException);
      expect(sent.single.url.queryParameters.containsKey('id'), isTrue);
    });
  });

  group('F23 loadFamilyContext', () {
    test('N: host context', () async {
      rest = (r) => _json(_hostCtx);
      final c = (await loadFamilyContext())!;
      expect([c.id, c.isHost, c.canManage, c.full, c.capacity, c.memberCount], ['g1', true, true, false, 6, 2]);
    });
    test('N: deputy can manage but is not host', () async {
      rest = (r) => _json({..._hostCtx, 'role': 'MEMBER', 'is_deputy': true});
      final c = (await loadFamilyContext())!;
      expect([c.isHost, c.isDeputy, c.canManage], [false, true, true]);
    });
    test('A: no group -> null', () async {
      rest = (r) => _json(null);
      expect(await loadFamilyContext(), isNull);
    });
    test('B: 6 of 6 is full, 5 of 6 is not', () async {
      rest = (r) => _json({..._hostCtx, 'member_count': 6});
      expect((await loadFamilyContext())!.full, isTrue);
      rest = (r) => _json({..._hostCtx, 'member_count': 5});
      expect((await loadFamilyContext())!.full, isFalse);
    });
    test('B: is_deputy is ignored for a HOST row', () async {
      rest = (r) => _json({..._hostCtx, 'is_deputy': true});
      expect((await loadFamilyContext())!.isDeputy, isFalse);
    });
  });

  group('F26 setMemberDeputy', () {
    test('N: promote sends p_rel and p_deputy=true', () async {
      await setMemberDeputy('rel-1', true);
      expect(jsonDecode(sent.single.body), {'p_rel': 'rel-1', 'p_deputy': true});
      expect(sent.single.url.path, endsWith('/rpc/set_family_deputy'));
    });
    test('N: demote sends p_deputy=false', () async {
      await setMemberDeputy('rel-1', false);
      expect((jsonDecode(sent.single.body) as Map)['p_deputy'], false);
    });
    test('A: non-host is refused (403) and surfaces', () async {
      rest = (r) => _json({'code': '42501', 'message': 'forbidden'}, status: 403);
      expect(() => setMemberDeputy('rel-1', true), throwsA(isA<PostgrestException>()));
    });
    test('B: success emits one familyChanges event', () async {
      var n = 0;
      final sub = familyChanges.listen((_) => n++);
      await setMemberDeputy('rel-1', true);
      await sub.cancel();
      expect(n, 1);
    });
    test('B: failure emits no event', () async {
      rest = (r) => _json({'code': '42501', 'message': 'x'}, status: 403);
      var n = 0;
      final sub = familyChanges.listen((_) => n++);
      await expectLater(setMemberDeputy('rel-1', true), throwsA(isA<PostgrestException>()));
      await sub.cancel();
      expect(n, 0);
    });
  });

  group('F27 setMemberSection', () {
    test('N: trims the section', () async {
      await setMemberSection('rel-1', '  Nhà nội ');
      expect(jsonDecode(sent.single.body), {'p_rel': 'rel-1', 'p_section': 'Nhà nội'});
    });
    test('N: null clears the section as an empty string', () async {
      await setMemberSection('rel-1', null);
      expect((jsonDecode(sent.single.body) as Map)['p_section'], '');
    });
    test('A: non-host refused', () async {
      rest = (r) => _json({'code': '42501', 'message': 'forbidden'}, status: 403);
      expect(() => setMemberSection('rel-1', 'Trẻ em'), throwsA(isA<PostgrestException>()));
    });
    test('B: loadMemberSections ignores blank sections and returns {} on error', () async {
      rest = (r) => _json([
            {'rel_id': 'a', 'section': ' Nhà nội '},
            {'rel_id': 'b', 'section': '  '},
            {'rel_id': 'c', 'section': null},
          ]);
      expect(await loadMemberSections(), {'a': 'Nhà nội'});
      rest = (r) => _json({'message': 'boom'}, status: 500);
      expect(await loadMemberSections(), isEmpty);
    });
    test('B: groupBySection puts unsectioned members last under "Chung"', () {
      final g = groupBySection<String>(['x', 'y', 'z'], (m) => m == 'y' ? 'Nhà nội' : null);
      expect(g.map((e) => e.$1).toList(), ['Nhà nội', memberSectionDefault]);
    });
  });

  group('F24 loadMyFamily', () {
    test('N: maps one RPC row to a (relationship, user) pair', () async {
      rest = _family();
      final list = await loadMyFamily();
      expect(list, hasLength(1));
      final (rel, user) = list.single;
      expect(rel.id, 'r1');
      expect(rel.relationship, 'Con');
      expect(rel.canEdit, isTrue);
      expect(user.id, 'p1');
      expect(user.fullName, 'Bé An');
      expect(memberLocked[rel], isFalse);
      expect(memberGroup[rel], 'g1');
    });
    test('N: asks get_family_group_members with the signed-in user as cg_id', () async {
      rest = _family();
      await loadMyFamily();
      final r = sent.firstWhere((r) => r.url.path.endsWith('/rpc/get_family_group_members'));
      expect(jsonDecode(r.body), {'cg_id': 'host-1'});
    });
    test('N: attaches section and deputy flag from the 125/130 RPCs', () async {
      rest = _family(
        sections: [
          {'rel_id': 'r1', 'section': 'Nhà nội'}
        ],
        deputies: [
          {'rel_id': 'r1'}
        ],
      );
      final (rel, _) = (await loadMyFamily()).single;
      expect(memberSection[rel], 'Nhà nội');
      expect(memberDeputy[rel], isTrue);
    });
    test('A: empty RPC list -> [] and no section/deputy RPC is made', () async {
      rest = _family(members: []);
      expect(await loadMyFamily(), isEmpty);
      expect(sent.any((r) => r.url.path.endsWith('/rpc/family_deputies')), isFalse);
      expect(sent.any((r) => r.url.path.endsWith('/rpc/family_member_sections')), isFalse);
    });
    test('A: RPC failure propagates', () async {
      rest = (r) => _json({'code': '42501', 'message': 'denied'}, status: 403);
      expect(loadMyFamily, throwsA(isA<PostgrestException>()));
    });
    test('B: locked member is flagged locked', () async {
      rest = _family(members: [
        {..._memberRow, 'locked': true}
      ]);
      final (rel, _) = (await loadMyFamily()).single;
      expect(memberLocked[rel], isTrue);
    });
    test('B: missing locked / group_id fall back to false / null', () async {
      rest = _family(members: [
        {..._memberRow, 'locked': null, 'group_id': null}
      ]);
      final (rel, _) = (await loadMyFamily()).single;
      expect(memberLocked[rel], isFalse);
      expect(memberGroup[rel], isNull);
    });
    test('B: failing section RPC does not hide the members', () async {
      rest = (r) => r.url.path.endsWith('/rpc/family_member_sections')
          ? _json({'message': 'boom'}, status: 500)
          : _family()(r);
      final (rel, _) = (await loadMyFamily()).single;
      expect(memberSection[rel], isNull);
    });
  });

  group('F25 loadJoinedGroup', () {
    final memberCtx = {..._hostCtx, 'role': 'MEMBER'};
    test('N: returns caregiver, members, group name, capacity and group id', () async {
      rest = _family(ctx: memberCtx, relRows: [_joinedRel]);
      final g = (await loadJoinedGroup())!;
      expect(g['groupName'], 'Nhà A');
      expect(g['capacity'], 6);
      expect(g['groupId'], 'g1');
      expect(g['isDeputy'], isFalse);
      final members = g['members'] as List;
      expect(members, hasLength(1));
      expect((members.single as dynamic).$2.fullName, 'Bé An');
    });
    test('N: members are fetched with the caregiver id of the joined row', () async {
      rest = _family(ctx: memberCtx, relRows: [_joinedRel]);
      await loadJoinedGroup();
      final r = sent.firstWhere((r) => r.url.path.endsWith('/rpc/get_family_group_members'));
      expect(jsonDecode(r.body), {'cg_id': 'host-1'});
      final rel = sent.firstWhere((r) => r.url.path.endsWith('/family_relationships'));
      expect(rel.url.queryParameters['patient_id'], 'eq.host-1');
    });
    test('N: a deputy is reported as deputy', () async {
      rest = _family(ctx: {...memberCtx, 'is_deputy': true}, relRows: [_joinedRel]);
      expect((await loadJoinedGroup())!['isDeputy'], isTrue);
    });
    test('A: the host of a group has no joined group -> null, no table read', () async {
      rest = _family(relRows: [_joinedRel]);
      expect(await loadJoinedGroup(), isNull);
      expect(sent.any((r) => r.url.path.endsWith('/family_relationships')), isFalse);
    });
    test('A: no group at all -> null', () async {
      rest = _family(ctx: null);
      expect(await loadJoinedGroup(), isNull);
    });
    test('A: context says member but no relationship row -> null', () async {
      rest = _family(ctx: memberCtx, relRows: []);
      expect(await loadJoinedGroup(), isNull);
    });
    test('B: a locked member in the list is flagged locked', () async {
      rest = _family(ctx: memberCtx, relRows: [_joinedRel], members: [
        {..._memberRow, 'locked': true}
      ]);
      final g = (await loadJoinedGroup())!;
      final rel = ((g['members'] as List).single as dynamic).$1;
      expect(memberLocked[rel], isTrue);
    });
    test('B: group name is null when the group embed is missing', () async {
      rest = _family(ctx: memberCtx, relRows: [
        {..._joinedRel, 'group': null}
      ]);
      expect((await loadJoinedGroup())!['groupName'], isNull);
    });
  });

  // Must stay last: signs the test user out.
  group('F24/F25 signed-out guard', () {
    test('B: signed out -> loadMyFamily returns [] and loadJoinedGroup null, no request', () async {
      await Supabase.instance.client.auth.signOut();
      sent.clear();
      expect(await loadMyFamily(), isEmpty);
      expect(await loadJoinedGroup(), isNull);
      expect(sent, isEmpty);
    });
  });
}
