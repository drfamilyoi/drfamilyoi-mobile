import 'dart:convert';

import 'package:drfamilyoi_mobile_pharmacist/features/ai/ai_chat_api.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/ai/ai_chat_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  late List<http.Request> reqs;
  AiChatStore store(Object body, {int status = 200}) {
    reqs = [];
    return AiChatStore(
      client: SupabaseClient(
        'https://example.supabase.co',
        'publishable-test-key',
        httpClient: MockClient((r) async {
          reqs.add(r);
          return http.Response(jsonEncode(body), status,
              headers: {'content-type': 'application/json'}, request: r);
        }),
      ),
      userId: () => 'user-1',
    );
  }

  String url() => Uri.decodeFull(reqs.last.url.toString());

  test('constructs without Supabase initialized', () {
    expect(() => AiChatStore(), returnsNormally);
  });

  test('list orders by updated_at desc and converts to local time', () async {
    final s = store([
      {
        'id': 's1',
        'title': 'Đau đầu',
        'preview': null,
        'message_count': 2,
        'updated_at': '2026-10-01T03:00:00Z',
      }
    ]);
    final out = await s.list();
    expect(url(), contains('order=updated_at.desc'));
    expect(out.single.id, 's1');
    expect(out.single.preview, isNull);
    expect(out.single.messageCount, 2);
    expect(out.single.updatedAt, DateTime.utc(2026, 10, 1, 3).toLocal());
    expect(out.single.updatedAt.isUtc, isFalse);
  });

  test('messages filters by session, orders by id, maps both roles', () async {
    final s = store([
      {
        'id': 1,
        'role': 'user',
        'content': 'Hỏi',
        'risk': null,
        'citations': [],
        'unverified': [],
        'ask_pharmacist': false,
      },
      {
        'id': 2,
        'role': 'assistant',
        'content': 'Đáp',
        'risk': 'HIGH',
        'citations': [
          {'type': 'drug', 'id': 'd1', 'label': 'Augmentin'},
          'bad',
        ],
        'unverified': ['x'],
        'ask_pharmacist': true,
      },
      {
        'id': 3,
        'role': 'assistant',
        'content': 'Lạ',
        'risk': 'WAT',
        'citations': [],
        'unverified': [],
        'ask_pharmacist': false,
      },
    ]);
    final out = await s.messages('s1');
    expect(url(), contains('session_id=eq.s1'));
    expect(url(), contains('order=id.asc'));
    expect(out[0].role, 'user');
    expect(out[0].text, 'Hỏi');
    final r = out[1].reply!;
    expect(out[1].role, 'assistant');
    expect(r.reply, 'Đáp');
    expect(r.risk, 'HIGH');
    expect(r.citations.single.label, 'Augmentin');
    expect(r.citations.single.type, 'drug');
    expect(r.citations.single.id, 'd1');
    expect(r.unverified, ['x']);
    expect(r.askPharmacist, isTrue);
    expect(out[2].reply!.risk, 'CAUTION');
  });

  test('saveExchange sends one POST with two rows and no user_id', () async {
    final s = store([
      {'id': 1, 'role': 'user'},
      {'id': 2, 'role': 'assistant'},
    ]);
    await s.saveExchange(
      's1',
      'Hỏi',
      const AiReply(
        reply: 'Đáp',
        risk: 'CAUTION',
        citations: [AiCitation('drug', 'd1', 'Augmentin')],
        unverified: ['x'],
        askPharmacist: true,
      ),
    );
    expect(reqs.where((r) => r.method == 'POST'), hasLength(1));
    expect(reqs, hasLength(1));
    final body = jsonDecode(reqs.single.body) as List;
    expect(body, hasLength(2));
    // postgrest-dart gửi một insert nhiều dòng kèm `columns` = hợp mọi khoá, và
    // khoá nào dòng không có thì thành NULL — `citations`/`unverified`/
    // `ask_pharmacist` là NOT NULL nên cả cặp từng bị từ chối (23502) ở DB thật.
    expect((body[0] as Map).keys.toSet(), (body[1] as Map).keys.toSet());
    expect(body[0], {
      'session_id': 's1',
      'role': 'user',
      'content': 'Hỏi',
      'risk': null,
      'citations': [],
      'unverified': [],
      'ask_pharmacist': false,
    });
    expect(body[1], {
      'session_id': 's1',
      'role': 'assistant',
      'content': 'Đáp',
      'risk': 'CAUTION',
      'citations': [
        {'type': 'drug', 'id': 'd1', 'label': 'Augmentin'}
      ],
      'unverified': ['x'],
      'ask_pharmacist': true,
    });
    expect(body.any((r) => (r as Map).containsKey('user_id')), isFalse);
  });

  test('createSession returns id and cuts title to 200', () async {
    final s = store({'id': 'new-id'}, status: 201);
    final id = await s.createSession('  ${'a' * 300}  ');
    expect(id, 'new-id');
    final body = jsonDecode(reqs.single.body) as Map;
    expect(body['title'], 'a' * 200);
    expect(body.containsKey('user_id'), isFalse);
  });

  test('delete / deleteAll use the right filters', () async {
    final s = store([], status: 200);
    await s.delete('s1');
    expect(reqs.last.method, 'DELETE');
    expect(url(), contains('id=eq.s1'));
    await s.deleteAll();
    expect(reqs.last.method, 'DELETE');
    expect(url(), contains('user_id=eq.user-1'));
  });
}
