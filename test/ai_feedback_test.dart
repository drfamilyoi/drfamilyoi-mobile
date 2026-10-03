import 'dart:convert';

import 'package:drfamilyoi_mobile_pharmacist/features/ai/ai_chat_api.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/ai/ai_chat_controller.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/ai/ai_chat_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _FakeApi extends AiChatApi {
  _FakeApi() : super(accessToken: () => 'tok');
  @override
  Future<AiReply> send(List<AiTurn> turns) async => const AiReply(reply: 'trả lời');
}

class _FakeStore extends AiChatStore {
  Map<String, List<AiTurn>> msgs = {};
  int _n = 0;
  int _id = 100;
  final calls = <(int, AiFeedback?)>[];
  Object? feedbackError;

  @override
  Future<List<AiChatSession>> list() async => [];
  @override
  Future<List<AiTurn>> messages(String id) async => msgs[id] ?? [];
  @override
  Future<String> createSession(String title) async => 's${++_n}';
  @override
  Future<int> saveExchange(String id, String q, AiReply r) async => ++_id;
  @override
  Future<void> setFeedback(int messageId, AiFeedback? f) async {
    if (feedbackError != null) throw feedbackError!;
    calls.add((messageId, f));
  }
}

void main() {
  group('store', () {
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

    Map<String, dynamic> row(int id, Object? fb) => {
          'id': id,
          'role': 'assistant',
          'content': 'Đáp',
          'risk': 'NONE',
          'citations': [],
          'unverified': [],
          'ask_pharmacist': false,
          'ai_message_feedback': fb,
        };

    test('messages reads id and feedback (map, list, empty, null)', () async {
      final s = store([
        row(1, {'vote': 'down', 'reason': 'WRONG', 'note': 'sai'}),
        row(2, [
          {'vote': 'up', 'reason': null, 'note': null}
        ]),
        row(3, []),
        row(4, null),
      ]);
      final out = await s.messages('s1');
      expect(Uri.decodeFull(reqs.last.url.toString()),
          contains('ai_message_feedback(vote,reason,note)'));
      expect(out.map((t) => t.id), [1, 2, 3, 4]);
      expect(out[0].feedback!.vote, 'down');
      expect(out[0].feedback!.reason, 'WRONG');
      expect(out[0].feedback!.note, 'sai');
      expect(out[1].feedback!.vote, 'up');
      expect(out[1].feedback!.reason, isNull);
      expect(out[2].feedback, isNull);
      expect(out[3].feedback, isNull);
    });

    test('saveExchange returns the assistant id even if rows are reversed', () async {
      final s = store([
        {'id': 8, 'role': 'assistant'},
        {'id': 7, 'role': 'user'},
      ]);
      final id = await s.saveExchange('s1', 'Hỏi', const AiReply(reply: 'Đáp'));
      expect(id, 8);
      expect(reqs.single.headers['Prefer'], contains('return=representation'));
    });

    test('setFeedback upserts with conflict target and no user_id', () async {
      final s = store([], status: 201);
      await s.setFeedback(5, const AiFeedback('down', reason: 'WRONG', note: 'n'));
      final r = reqs.single;
      expect(r.method, 'POST');
      expect(r.url.queryParameters['on_conflict'], 'message_id,user_id');
      expect(r.headers['Prefer'], contains('resolution=merge-duplicates'));
      expect(jsonDecode(r.body),
          {'message_id': 5, 'vote': 'down', 'reason': 'WRONG', 'note': 'n'});
    });

    test('setFeedback up sends null reason and note', () async {
      final s = store([], status: 201);
      await s.setFeedback(5, const AiFeedback('up', reason: 'WRONG', note: 'x'));
      expect(jsonDecode(reqs.single.body),
          {'message_id': 5, 'vote': 'up', 'reason': null, 'note': null});
    });

    test('setFeedback null deletes by message_id', () async {
      final s = store([], status: 200);
      await s.setFeedback(5, null);
      expect(reqs.single.method, 'DELETE');
      expect(Uri.decodeFull(reqs.single.url.toString()), contains('message_id=eq.5'));
    });
  });

  group('controller', () {
    late _FakeStore store;
    late AiChatController c;
    setUp(() {
      store = _FakeStore();
      c = AiChatController(api: _FakeApi(), store: store);
    });

    Future<AiTurn> sent() async {
      await c.send('hỏi');
      await c.saving;
      return c.turns.last;
    }

    test('assistant turn gets its id after save', () async {
      final t = await sent();
      expect(t.id, 101);
      expect(c.turns.first.id, isNull);
    });

    test('vote up, down, down again; down to up clears reason', () async {
      final t = await sent();
      await c.vote(t, 'up');
      expect(c.turns.last.feedback!.vote, 'up');
      await c.vote(t, 'down'); // t is stale: still resolved by id
      expect(c.turns.last.feedback!.vote, 'down');
      await c.setReason(t, 'WRONG', note: '  sai rồi  ');
      expect(c.turns.last.feedback!.reason, 'WRONG');
      expect(c.turns.last.feedback!.note, 'sai rồi');
      await c.vote(t, 'up');
      expect(c.turns.last.feedback!.vote, 'up');
      expect(c.turns.last.feedback!.reason, isNull);
      expect(c.turns.last.feedback!.note, isNull);
      await c.vote(t, 'up'); // same vote removes it
      expect(c.turns.last.feedback, isNull);
      expect(store.calls.map((e) => (e.$1, e.$2?.vote, e.$2?.reason)), [
        (101, 'up', null),
        (101, 'down', null),
        (101, 'down', 'WRONG'),
        (101, 'up', null),
        (101, null, null),
      ]);
      expect(store.calls[2].$2!.note, 'sai rồi');
    });

    test('vote without id does nothing', () async {
      await sent();
      await c.vote(AiTurn.assistant(const AiReply(reply: 'x')), 'up');
      expect(store.calls, isEmpty);
    });

    test('store error restores previous state and rethrows', () async {
      final t = await sent();
      await c.vote(t, 'up');
      store.feedbackError = Exception('rls');
      await expectLater(c.vote(t, 'down'), throwsException);
      expect(c.turns.last.feedback!.vote, 'up');
      await expectLater(c.vote(t, 'up'), throwsException);
      expect(c.turns.last.feedback!.vote, 'up');
    });

    test('setReason ignored unless down; note cut to 500, empty is null', () async {
      final t = await sent();
      await c.setReason(t, 'WRONG');
      expect(store.calls, isEmpty);
      await c.vote(t, 'up');
      await c.setReason(t, 'WRONG');
      expect(store.calls.length, 1);
      await c.vote(t, 'down');
      await c.setReason(t, 'OTHER', note: 'a' * 600);
      expect(c.turns.last.feedback!.note, 'a' * 500);
      await c.setReason(t, 'OTHER', note: '   ');
      expect(c.turns.last.feedback!.note, isNull);
    });

    test('open carries ids and feedback', () async {
      store.msgs['x'] = [
        const AiTurn.user('q'),
        AiTurn.assistant(const AiReply(reply: 'r'),
            id: 9, feedback: const AiFeedback('down', reason: 'UNCLEAR')),
      ];
      expect(await c.open('x'), isTrue);
      expect(c.turns.last.id, 9);
      expect(c.turns.last.feedback!.reason, 'UNCLEAR');
      await c.vote(c.turns.last, 'down'); // removes
      expect(c.turns.last.feedback, isNull);
      expect(store.calls.single, (9, null));
    });

    test('id is not attached after newSession', () async {
      await c.send('hỏi');
      c.newSession();
      await c.saving;
      expect(c.turns, isEmpty);
    });
  });
}
