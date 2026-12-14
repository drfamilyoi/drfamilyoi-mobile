import 'dart:async';
import 'dart:convert';

import 'package:drfamilyoi_mobile_pharmacist/features/ai/ai_chat_api.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/ai/ai_chat_controller.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/ai/ai_chat_store.dart';
import 'package:drfamilyoi_mobile_pharmacist/prototype/design.dart';
import 'package:drfamilyoi_mobile_pharmacist/prototype/screens/screens_ai.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _FakeApi extends AiChatApi {
  _FakeApi() : super(accessToken: () => 'tok');
  @override
  Future<AiReply> send(List<AiTurn> turns, {bool fallback = false}) async => const AiReply(reply: 'trả lời');
}

class _FakeStore extends AiChatStore {
  Map<String, List<AiTurn>> msgs = {};
  int _n = 0;
  int _id = 100;
  final calls = <(int, AiFeedback?)>[];
  Object? feedbackError;
  Completer<void>? feedbackGate; // nếu có, setFeedback chờ nó
  Completer<void>? saveGate; // nếu có, saveExchange chờ nó

  @override
  Future<List<AiChatSession>> list({int limit = AiChatStore.pageSize, DateTime? before}) async => [];
  @override
  Future<int> count() async => 0;
  @override
  Future<List<AiTurn>> messages(String id) async => msgs[id] ?? [];
  @override
  Future<String> createSession(String title, {String? requestId}) async => 's${++_n}';
  @override
  Future<int> saveExchange(String id, String q, AiReply r, {String? exchangeId}) async {
    await saveGate?.future;
    return ++_id;
  }
  @override
  Future<void> setFeedback(int messageId, AiFeedback? f) async {
    await feedbackGate?.future;
    if (feedbackError != null) throw feedbackError!;
    calls.add((messageId, f));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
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

    test('B: a short note is kept as-is (FE-24/04)', () async {
      final t = await sent();
      await c.vote(t, 'down');
      await c.setReason(t, 'OTHER', note: 'a');
      expect(c.turns.last.feedback!.reason, 'OTHER');
      expect(c.turns.last.feedback!.note, 'a');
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

    test('second vote while the first is in flight is ignored', () async {
      final t = await sent();
      store.feedbackGate = Completer();
      final first = c.vote(t, 'up');
      expect(c.isVoting(t.id!), isTrue);
      await c.vote(t, 'down');
      await c.setReason(t, 'WRONG');
      store.feedbackGate!.complete();
      await first;
      expect(c.isVoting(t.id!), isFalse);
      expect(store.calls.map((e) => e.$2?.vote), ['up']);
      expect(c.turns.last.feedback!.vote, 'up');
    });

    test('id is not attached after newSession', () async {
      await c.send('hỏi');
      c.newSession();
      await c.saving;
      expect(c.turns, isEmpty);
    });
  });

  group('S28 widget', () {
    GoogleFonts.config.allowRuntimeFetching = false;
    late _FakeStore store;
    late AiChatController c;
    setUp(() => store = _FakeStore());

    Future<void> settle(WidgetTester t) async {
      for (var i = 0; i < 5; i++) {
        await t.pump(const Duration(milliseconds: 50));
      }
      await t.pumpAndSettle();
    }

    Future<void> pumpApp(WidgetTester t) async {
      // Dựng trong thân test (không phải setUp) để Future nội bộ cùng zone.
      c = AiChatController(api: _FakeApi(), store: store);
      t.view.physicalSize = const Size(1200, 4000);
      addTearDown(t.view.reset);
      await t.pumpWidget(MaterialApp(
        scaffoldMessengerKey: scaffoldMessengerKey,
        home: S28(chat: c),
        onGenerateRoute: (r) => MaterialPageRoute(
            settings: r, builder: (_) => Scaffold(body: Text('ROUTE ${r.name}'))),
      ));
      await settle(t);
    }

    Future<void> asked(WidgetTester t) async {
      await pumpApp(t);
      await c.send('hỏi');
      await c.saving;
      await settle(t);
    }

    Finder thumb(String k, [int id = 101]) => find.byKey(Key('s28-$k-$id'));
    Color? colorOf(WidgetTester t, String k, [int id = 101]) => t
        .widget<Icon>(find.descendant(of: thumb(k, id), matching: find.byType(Icon)))
        .color;

    testWidgets('up toggles green and back', (t) async {
      await asked(t);
      expect(colorOf(t, 'up'), T.n500);
      await t.tap(thumb('up'));
      await settle(t);
      expect(store.calls.last.$2!.vote, 'up');
      expect(colorOf(t, 'up'), T.greenHover);
      await t.tap(thumb('up'));
      await settle(t);
      expect(store.calls.last, (101, null));
      expect(colorOf(t, 'up'), T.n500);
    });

    testWidgets('down opens sheet; Khó hiểu + Gửi stores UNCLEAR', (t) async {
      await asked(t);
      await t.tap(thumb('down'));
      await settle(t);
      expect(colorOf(t, 'down'), T.infoInk);
      expect(find.text('Câu trả lời chưa ổn ở đâu?'), findsOneWidget);
      await t.tap(find.text('Khó hiểu'));
      await settle(t);
      await t.tap(find.byKey(const Key('s28-reason-send')));
      await settle(t);
      expect(store.calls.last.$2!.reason, 'UNCLEAR');
      expect(find.text('Câu trả lời chưa ổn ở đâu?'), findsNothing);
      expect(find.text('Cảm ơn bạn đã góp ý.'), findsOneWidget);
    });

    testWidgets('Gửi does nothing until a reason is picked', (t) async {
      await asked(t);
      await t.tap(thumb('down'));
      await settle(t);
      await t.tap(find.byKey(const Key('s28-reason-send')));
      await settle(t);
      expect(store.calls.length, 1);
      expect(find.text('Câu trả lời chưa ổn ở đâu?'), findsOneWidget);
    });

    testWidgets('Bỏ qua keeps the down vote, no reason call', (t) async {
      await asked(t);
      await t.tap(thumb('down'));
      await settle(t);
      await t.tap(find.byKey(const Key('s28-reason-skip')));
      await settle(t);
      expect(store.calls.length, 1);
      expect(c.turns.last.feedback!.vote, 'down');
      expect(c.turns.last.feedback!.reason, isNull);
      expect(colorOf(t, 'down'), T.infoInk);
    });

    testWidgets('Khác shows the note field and sends the note', (t) async {
      await asked(t);
      await t.tap(thumb('down'));
      await settle(t);
      expect(find.byKey(const Key('s28-reason-note')), findsNothing);
      await t.tap(find.text('Khác'));
      await settle(t);
      await t.enterText(find.byKey(const Key('s28-reason-note')), 'thiếu liều');
      await t.tap(find.byKey(const Key('s28-reason-send')));
      await settle(t);
      expect(store.calls.last.$2!.reason, 'OTHER');
      expect(store.calls.last.$2!.note, 'thiếu liều');
    });

    testWidgets('answer without id is inert', (t) async {
      store.saveGate = Completer();
      await pumpApp(t);
      await c.send('hỏi');
      await settle(t);
      expect(c.turns.last.id, isNull);
      // Không key: tìm theo màu T.n300 (mờ), cái đầu tiên là 👍.
      final dim = find.byWidgetPredicate((w) => w is Icon && w.color == T.n300);
      expect(dim, findsNWidgets(2));
      await t.tap(dim.first, warnIfMissed: false);
      await t.tap(dim.last, warnIfMissed: false);
      await settle(t);
      expect(store.calls, isEmpty);
      expect(find.text('Câu trả lời chưa ổn ở đâu?'), findsNothing);
      store.saveGate!.complete();
      await c.saving;
      await settle(t);
    });

    testWidgets('store error shows toast and restores the icon', (t) async {
      await asked(t);
      store.feedbackError = Exception('rls');
      await t.tap(thumb('up'));
      await settle(t);
      expect(find.text('Chưa lưu được đánh giá. Thử lại sau.'), findsOneWidget);
      expect(colorOf(t, 'up'), T.n500);
    });

    testWidgets('old session with a down vote shows red (AC4)', (t) async {
      store.msgs['x'] = [
        const AiTurn.user('q'),
        AiTurn.assistant(const AiReply(reply: 'r'), id: 9, feedback: const AiFeedback('down')),
      ];
      await pumpApp(t);
      expect(await c.open('x'), isTrue);
      await settle(t);
      expect(colorOf(t, 'down', 9), T.infoInk);
    });
  });
}
