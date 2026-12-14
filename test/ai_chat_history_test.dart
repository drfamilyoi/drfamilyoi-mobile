import 'dart:async';

import 'package:drfamilyoi_mobile_pharmacist/features/ai/ai_chat_api.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/ai/ai_chat_controller.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/ai/ai_chat_store.dart';
import 'package:drfamilyoi_mobile_pharmacist/prototype/screens/screens_ai.dart';
import 'package:drfamilyoi_mobile_pharmacist/prototype/screens/screens_extra.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

class _FakeApi extends AiChatApi {
  _FakeApi(this.handler) : super(accessToken: () => 'tok');
  final Future<AiReply> Function(List<AiTurn> turns) handler;
  @override
  Future<AiReply> send(List<AiTurn> turns, {bool fallback = false}) => handler(turns);
}

Future<AiReply> _ok(List<AiTurn> _) async => const AiReply(reply: 'trả lời');

AiChatSession _s(String id) => AiChatSession(
    id: id, title: 't', preview: null, messageCount: 2, updatedAt: DateTime(2026));

AiChatSession _at(String id, DateTime t, {String? preview}) => AiChatSession(
    id: id, title: 'Tiêu đề $id', preview: preview, messageCount: 4, updatedAt: t);

class _FakeStore extends AiChatStore {
  List<AiChatSession> sessionList = [];
  Map<String, List<AiTurn>> msgs = {};
  final created = <String>[];
  final exchangeAttempts = <String?>[];
  final saved = <(String, String, String)>[]; // sessionId, question, reply
  final deleted = <String>[];
  bool deletedAll = false;
  Object? listError, messagesError, saveError;
  Completer<void>? createGate; // nếu có, createSession chờ nó
  Completer<void>? listGate; // nếu có, list chờ nó (rồi trả sessionList lúc gọi)
  int _n = 0;

  final listCalls = <DateTime?>[];

  @override
  Future<List<AiChatSession>> list({int limit = AiChatStore.pageSize, DateTime? before}) async {
    if (listError != null) throw listError!;
    listCalls.add(before);
    final snapshot = [for (final s in sessionList) if (before == null || s.updatedAt.isBefore(before)) s]
        .take(limit).toList();
    await listGate?.future;
    return snapshot;
  }

  @override
  Future<int> count() async {
    if (listError != null) throw listError!;
    final n = sessionList.length;
    await listGate?.future;
    return n;
  }

  @override
  Future<List<AiTurn>> messages(String id) async {
    if (messagesError != null) throw messagesError!;
    return msgs[id] ?? [];
  }

  @override
  Future<String> createSession(String title, {String? requestId}) async {
    await createGate?.future;
    created.add(title);
    return 's${++_n}';
  }

  @override
  Future<int> saveExchange(String id, String q, AiReply r, {String? exchangeId}) async {
    exchangeAttempts.add(exchangeId);
    if (saveError != null) throw saveError!;
    saved.add((id, q, r.reply));
    return ++_msgId;
  }

  int _msgId = 100;
  final feedbackCalls = <(int, AiFeedback?)>[];
  Object? feedbackError;

  @override
  Future<void> setFeedback(int messageId, AiFeedback? f) async {
    if (feedbackError != null) throw feedbackError!;
    feedbackCalls.add((messageId, f));
  }

  @override
  Future<void> delete(String id) async {
    deleted.add(id);
    sessionList.removeWhere((e) => e.id == id);
  }

  @override
  Future<void> deleteAll() async {
    deletedAll = true;
    sessionList.clear();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _FakeStore store;
  AiChatController make([Future<AiReply> Function(List<AiTurn>)? h]) =>
      AiChatController(api: _FakeApi(h ?? _ok), store: store);

  setUp(() => store = _FakeStore());

  testWidgets('S28 pull refresh retains unsent input and never submits a message', (tester) async {
    GoogleFonts.config.allowRuntimeFetching = false;
    var sends = 0;
    final c = make((_) async { sends++; return const AiReply(reply: 'unused'); });
    await tester.pumpWidget(MaterialApp(home: S28(chat: c)));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'unsent question');
    store.sessionList = [_s('remote')];
    await tester.widget<RefreshIndicator>(find.byType(RefreshIndicator)).onRefresh();
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, 'unsent question');
    expect(c.sessionCount, 1);
    expect(sends, 0);
    expect(store.created, isEmpty);
    expect(store.saved, isEmpty);
    await tester.pumpWidget(const SizedBox());
    c.dispose();
  });

  test('refresh reads stored history without sending and retains local task cards', () async {
    var sends = 0;
    store.sessionList = [_s('one')];
    const task = AiReply(reply: 'Existing answer', schedule: {'drugName': 'Test'});
    store.msgs['one'] = [const AiTurn.user('question'), AiTurn.assistant(task, id: 1)];
    final c = make((_) async { sends++; return const AiReply(reply: 'unused'); });
    await c.load();
    store.msgs['one'] = [const AiTurn.user('question'),
      AiTurn.assistant(const AiReply(reply: 'Existing answer'), id: 1, feedback: const AiFeedback('up')),
      const AiTurn.user('remote question'), AiTurn.assistant(const AiReply(reply: 'remote answer'), id: 2)];
    await c.refreshHistory();
    expect(sends, 0);
    expect(c.turns.length, 4);
    expect(c.turns[1].reply!.schedule, {'drugName': 'Test'});
    expect(c.turns[1].feedback!.vote, 'up');
    c.dispose();
  });

  test('late refresh after clear cannot restore another account conversation', () async {
    store.sessionList = [_s('old')];
    store.msgs['old'] = [const AiTurn.user('private')];
    final c = make();
    await c.load();
    store.listGate = Completer<void>();
    final read = c.refreshHistory();
    await Future<void>.delayed(Duration.zero);
    c.clear();
    store.listGate!.complete();
    await read;
    expect(c.turns, isEmpty);
    expect(c.sessionCount, 0);
    c.dispose();
  });

  test('load khôi phục phiên mới nhất', () async {
    const reply = AiReply(
      reply: 'Cẩn thận',
      risk: 'HIGH',
      citations: [AiCitation('drug', 'd1', 'Augmentin')],
      askPharmacist: true,
    );
    store.sessionList = [_s('new'), _s('old')];
    store.msgs['new'] = [const AiTurn.user('hỏi'), AiTurn.assistant(reply)];
    final c = make();
    await c.load();
    expect(c.sessionId, 'new');
    expect(c.sessionCount, 2);
    expect(c.turns.length, 2);
    final r = c.turns[1].reply!;
    expect(r.risk, 'HIGH');
    expect(r.citations.single.label, 'Augmentin');
    expect(r.askPharmacist, isTrue);
  });

  test('load lỗi không làm hỏng lượt gửi sau đó', () async {
    store.listError = Exception('boom');
    final c = make();
    await c.load();
    expect(c.turns, isEmpty);
    await c.send('hi');
    await c.saving;
    expect(c.turns.length, 2);
    expect(store.saved.length, 1);
  });

  test('gửi thành công đầu tiên tạo phiên và ghi một cặp', () async {
    final c = make();
    await c.send('  Thuốc A?  ');
    await c.saving;
    expect(store.created, ['Thuốc A?']);
    expect(store.saved, [('s1', 'Thuốc A?', 'trả lời')]);
    expect(c.sessionId, 's1');
    expect(c.sessionCount, 1);
  });

  test('lượt thứ hai dùng lại phiên', () async {
    final c = make();
    await c.send('a');
    await c.send('b');
    await c.saving;
    expect(store.created.length, 1);
    expect(store.saved.map((e) => e.$1), ['s1', 's1']);
    expect(c.sessionCount, 1);
  });

  test('lượt hỏng không ghi; thử lại thành công ghi đúng một lần', () async {
    var fail = true;
    final c = make((_) async {
      if (fail) throw const AiChatException('lỗi');
      return const AiReply(reply: 'ok');
    });
    await c.send('q');
    await c.saving;
    expect(store.saved, isEmpty);
    expect(store.created, isEmpty);
    fail = false;
    await c.retry();
    await c.saving;
    expect(store.saved, [('s1', 'q', 'ok')]);
  });

  test('hai lượt sát nhau chỉ tạo một phiên', () async {
    store.createGate = Completer();
    final c = make();
    await c.send('a');
    await c.send('b'); // lần ghi đầu còn kẹt ở createSession
    store.createGate!.complete();
    await c.saving;
    expect(store.created, ['a']);
    expect(store.saved.map((e) => e.$2), ['a', 'b']);
    expect(store.saved.every((e) => e.$1 == 's1'), isTrue);
    expect(c.sessionCount, 1);
  });

  test('lưu lại câu trả lời đã có theo đúng thứ tự trong cùng hội thoại', () async {
    var calls = 0;
    final c = make((turns) {
      calls++;
      return _ok(turns);
    });
    store.saveError = Exception('rls');
    await c.send('a');
    await c.saving;
    expect(c.turns.length, 2);
    expect(c.turns.last.error, isNull);
    expect(c.historySaveFailed, isTrue);
    store.saveError = null;
    await c.retryHistorySave();
    expect(calls, 1);
    expect(store.exchangeAttempts.first, isNotNull);
    expect(store.exchangeAttempts, [store.exchangeAttempts.first, store.exchangeAttempts.first]);
    expect(c.historySaveFailed, isFalse);
    expect(c.turns.length, 2);
    expect(store.saved.map((e) => e.$2), ['a']);
    await c.send('b');
    await c.saving;
    expect(store.saved.map((e) => e.$2), ['a', 'b']);
    expect(store.saved.map((e) => e.$1).toSet(), {'s1'});
  });

  test('open đổi lượt + sessionId; lỗi trả false và giữ nguyên', () async {
    store.msgs['x'] = [
      const AiTurn.user('cũ'),
      AiTurn.assistant(const AiReply(reply: 'r')),
    ];
    final c = make();
    await c.send('a');
    await c.saving;
    expect(await c.open('x'), isTrue);
    expect(c.sessionId, 'x');
    expect(c.turns.first.text, 'cũ');
    store.messagesError = Exception('net');
    expect(await c.open('y'), isFalse);
    expect(c.sessionId, 'x');
    expect(c.turns.first.text, 'cũ');
  });

  test('newSession rồi gửi tạo phiên mới', () async {
    final c = make();
    await c.send('a');
    await c.saving;
    c.newSession();
    expect(c.turns, isEmpty);
    expect(c.sessionId, isNull);
    await c.send('b');
    await c.saving;
    expect(store.created, ['a', 'b']);
    expect(c.sessionId, 's2');
    expect(c.sessionCount, 2);
  });

  test('deleteSession phiên đang mở làm trống hội thoại', () async {
    final c = make();
    await c.send('a');
    await c.saving;
    await c.deleteSession('s1');
    expect(store.deleted, ['s1']);
    expect(c.turns, isEmpty);
    expect(c.sessionId, isNull);
    expect(c.sessionCount, 0);
  });

  test('deleteAll', () async {
    final c = make();
    await c.send('a');
    await c.saving;
    await c.deleteAll();
    expect(store.deletedAll, isTrue);
    expect(c.turns, isEmpty);
    expect(c.sessionCount, 0);
  });

  test('clear khi lần ghi đang chờ thì không ghi gì nữa', () async {
    store.createGate = Completer();
    final c = make();
    await c.send('a');
    c.clear();
    store.createGate!.complete();
    await c.saving;
    expect(store.saved, isEmpty);
    expect(c.sessionId, isNull);
    expect(c.sessionCount, 0);
  });

  test('load bỏ kết quả khi clear giữa chừng', () async {
    store.sessionList = [_s('a')];
    store.msgs['a'] = [const AiTurn.user('x')];
    store.listGate = Completer();
    final c = make();
    final f = c.load();
    c.clear();
    store.listGate!.complete();
    await f;
    expect(c.turns, isEmpty);
    expect(c.sessionId, isNull);
    expect(c.sessionCount, 0);
  });

  test('load không đè lượt khi người dùng đã gửi', () async {
    store.sessionList = [_s('a'), _s('b')];
    store.msgs['a'] = [const AiTurn.user('cũ')];
    store.listGate = Completer();
    final c = make();
    final f = c.load();
    await c.send('mới');
    store.listGate!.complete();
    await f;
    await c.saving;
    expect(c.turns.first.text, 'mới');
    expect(c.sessionId, 's1');
    expect(c.sessionCount, 3); // 2 có sẵn + phiên vừa tạo
  });

  test('open phiên B khi lần ghi hội thoại mới đang chờ: ghi vào phiên mới, không vào B',
      () async {
    store.msgs['B'] = [const AiTurn.user('của B')];
    store.createGate = Completer();
    final c = make();
    await c.send('mới');
    expect(await c.open('B'), isTrue);
    store.createGate!.complete();
    await c.saving;
    expect(c.sessionId, 'B');
    expect(c.turns.single.text, 'của B');
    expect(store.saved, [('s1', 'mới', 'trả lời')]);
    await c.send('tiếp');
    await c.saving;
    expect(store.saved.last, ('B', 'tiếp', 'trả lời'));
    expect(store.created, ['mới']);
  });

  test('newSession khi lần ghi đang chờ: ghi cũ vẫn vào phiên của nó, câu sau tạo phiên khác',
      () async {
    store.createGate = Completer();
    final c = make();
    await c.send('a');
    c.newSession();
    store.createGate!.complete();
    await c.saving;
    expect(store.saved, [('s1', 'a', 'trả lời')]);
    expect(c.sessionId, isNull);
    await c.send('b');
    await c.saving;
    expect(store.created, ['a', 'b']);
    expect(store.saved.last, ('s2', 'b', 'trả lời'));
    expect(c.sessionId, 's2');
  });

  group('S28 + S50', () {
    GoogleFonts.config.allowRuntimeFetching = false;

    // Các Future giả xong sau vài vòng microtask; một pumpAndSettle không đủ.
    Future<void> settle(WidgetTester t) async {
      for (var i = 0; i < 5; i++) {
        await t.pump(const Duration(milliseconds: 50));
      }
      await t.pumpAndSettle();
    }

    Future<void> pumpApp(WidgetTester t, Widget home) async {
      // Khung đủ cao để S28 không tự cuộn xuống đáy và đẩy dòng lịch sử ra ngoài.
      t.view.physicalSize = const Size(1200, 4000);
      addTearDown(t.view.reset);
      await t.pumpWidget(MaterialApp(
        home: home,
        onGenerateRoute: (r) => MaterialPageRoute(
            settings: r, builder: (_) => Scaffold(body: Text('ROUTE ${r.name}'))),
      ));
      await settle(t);
    }

    testWidgets('S28 hiện phiên mới nhất và lối mở lịch sử', (t) async {
      store.sessionList = [_s('n'), _s('o')];
      store.msgs['n'] = [const AiTurn.user('câu hỏi mới'), AiTurn.assistant(const AiReply(reply: 'câu trả lời mới'))];
      await pumpApp(t, S28(chat: make()));
      expect(find.byTooltip('Lịch sử trò chuyện'), findsOneWidget);
      expect(find.text('câu hỏi mới'), findsOneWidget);
      expect(find.textContaining('câu trả lời mới'), findsOneWidget);
    });

    testWidgets('+ Mới làm trống hội thoại, câu tiếp theo tạo phiên thứ 3', (t) async {
      store.sessionList = [_s('n'), _s('o')];
      store.msgs['n'] = [const AiTurn.user('câu hỏi mới')];
      final c = make();
      await pumpApp(t, S28(chat: c));
      await t.tap(find.byKey(const Key('s28-new')));
      await settle(t);
      expect(find.text('câu hỏi mới'), findsNothing);
      expect(c.sessionId, isNull);
      await c.send('hỏi tiếp');
      await c.saving;
      await settle(t);
      expect(store.created, ['hỏi tiếp']);
      expect(c.sessionCount, 3);
    });

    final now = DateTime.now();
    final startOfToday = DateTime(now.year, now.month, now.day);
    List<AiChatSession> three() => [
          _at('a', startOfToday.add(const Duration(minutes: 5)), preview: 'xem trước a'),
          _at('b', startOfToday.subtract(const Duration(days: 3))),
          _at('c', startOfToday.subtract(const Duration(days: 30))),
        ];

    testWidgets('S50 chia nhóm đúng thứ tự và mở phiên khi bấm', (t) async {
      store.sessionList = three();
      store.msgs['b'] = [const AiTurn.user('của b')];
      final c = make();
      await pumpApp(t, S50(chat: c));
      double y(String s) => t.getTopLeft(find.text(s)).dy;
      expect(y('Hôm nay') < y('Tiêu đề a'), isTrue);
      expect(y('Tiêu đề a') < y('7 ngày qua'), isTrue);
      expect(y('7 ngày qua') < y('Tiêu đề b'), isTrue);
      expect(y('Tiêu đề b') < y('Cũ hơn'), isTrue);
      expect(y('Cũ hơn') < y('Tiêu đề c'), isTrue);
      expect(find.text('xem trước a'), findsOneWidget);
      expect(find.text('4 tin'), findsNothing);
      await t.tap(find.text('Tiêu đề b'));
      await settle(t);
      expect(c.sessionId, 'b');
      expect(find.text('ROUTE s28'), findsOneWidget);
    });

    testWidgets('chọn phiên từ lịch sử quay về màn chat đang mở', (t) async {
      store.sessionList = three();
      store.msgs['b'] = [const AiTurn.user('Câu hỏi trước đó')];
      final chat = make();
      await t.pumpWidget(MaterialApp(
        home: S28(chat: chat),
        onGenerateRoute: (route) => MaterialPageRoute(
          settings: route,
          builder: (_) => S50(chat: chat),
        ),
      ));
      await settle(t);
      await t.tap(find.byKey(const Key('s28-history')));
      await settle(t);
      await t.tap(find.text('Tiêu đề b'));
      await settle(t);
      expect(find.byType(S50), findsNothing);
      expect(find.text('Câu hỏi trước đó'), findsOneWidget);
      expect(t.state<NavigatorState>(find.byType(Navigator)).canPop(), isFalse);
    });

    testWidgets('S50 đọc một trang, "Tải thêm" đọc trang sau; huy hiệu đếm đủ (DFOI-471)', (t) async {
      store.sessionList = [
        for (var i = 0; i < AiChatStore.pageSize + 5; i++)
          _at('p$i', startOfToday.subtract(Duration(days: 30, minutes: i))),
      ];
      final c = make();
      await pumpApp(t, S50(chat: c));
      expect(store.listCalls, [null]);
      expect(c.sessionCount, AiChatStore.pageSize + 5);
      expect(find.text('Tiêu đề p${AiChatStore.pageSize}'), findsNothing);
      // Cuộn tới cuối: PageContinuation tự tải trang sau (hoặc bấm "Tải thêm").
      await t.scrollUntilVisible(find.byKey(const ValueKey('s50-more')), 200);
      await settle(t);
      if (find.text('Tải thêm').evaluate().isNotEmpty) {
        await t.tap(find.text('Tải thêm'));
        await settle(t);
      }
      expect(store.listCalls.length, 2);
      expect(store.listCalls.last, store.sessionList[AiChatStore.pageSize - 1].updatedAt);
      await t.scrollUntilVisible(find.text('Tiêu đề p${AiChatStore.pageSize + 4}'), 200);
      expect(find.text('Tải thêm'), findsNothing);
    });

    testWidgets('S50 bỏ nhóm rỗng', (t) async {
      store.sessionList = [_at('c', startOfToday.subtract(const Duration(days: 30)))];
      await pumpApp(t, S50(chat: make()));
      expect(find.text('Hôm nay'), findsNothing);
      expect(find.text('7 ngày qua'), findsNothing);
      expect(find.text('Cũ hơn'), findsOneWidget);
    });

    testWidgets('S50 vuốt + Xoá xoá khỏi list và store; Huỷ giữ lại', (t) async {
      store.sessionList = three();
      await pumpApp(t, S50(chat: make()));
      await t.drag(find.byKey(const Key('s50-b')), const Offset(-500, 0));
      await settle(t);
      expect(find.text('Xoá cuộc trò chuyện này?'), findsOneWidget);
      await t.tap(find.text('Huỷ'));
      await settle(t);
      expect(store.deleted, isEmpty);
      expect(find.text('Tiêu đề b'), findsOneWidget);
      await t.drag(find.byKey(const Key('s50-b')), const Offset(-500, 0));
      await settle(t);
      await t.tap(find.text('Xoá'));
      await settle(t);
      expect(store.deleted, ['b']);
      expect(find.text('Tiêu đề b'), findsNothing);
      expect(find.text('Tiêu đề a'), findsOneWidget);
    });

    testWidgets('S50 xoá xong không tải lại (không nháy vòng quay)', (t) async {
      store.sessionList = three();
      await pumpApp(t, S50(chat: make()));
      store.listGate = Completer<void>(); // tải lại sẽ treo ở vòng quay
      await t.drag(find.byKey(const Key('s50-b')), const Offset(-500, 0));
      await settle(t);
      await t.tap(find.text('Xoá'));
      await settle(t);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.text('Tiêu đề a'), findsOneWidget);
      expect(find.text('Tiêu đề b'), findsNothing);
    });

    testWidgets('+ Mới vẫn bấm được khi hội thoại dài đã cuộn xuống cuối', (t) async {
      store.sessionList = [_s('n')];
      store.msgs['n'] = [
        for (var i = 0; i < 15; i++) ...[
          AiTurn.user('hỏi $i'),
          AiTurn.assistant(AiReply(reply: 'trả lời $i\n' * 4)),
        ],
      ];
      final c = make();
      t.view.physicalSize = const Size(1200, 2000);
      addTearDown(t.view.reset);
      await t.pumpWidget(MaterialApp(home: S28(chat: c)));
      await settle(t);
      expect(find.text('hỏi 0').hitTestable(), findsNothing, reason: 'đã cuộn xuống cuối');
      await t.tap(find.byKey(const Key('s28-new')));
      await settle(t);
      expect(c.turns, isEmpty);
      expect(c.sessionId, isNull);
    });

    testWidgets('mở phiên dài từ S50 thì vào tận đáy; cuộn lên có nút về đáy', (t) async {
      store.sessionList = [_s('n'), _s('o')];
      // Dài, cao không đều: ListView ước lượng đáy sai, phải xuống tới đáy thật.
      store.msgs['o'] = [
        for (var i = 0; i < 60; i++) ...[
          AiTurn.user('hỏi $i'),
          AiTurn.assistant(AiReply(reply: 'trả lời $i\n' * (1 + i % 9))),
        ],
      ];
      final c = make();
      expect(await c.open('o'), isTrue); // như S50 mở rồi mới goRoot('s28')
      t.view.physicalSize = const Size(1200, 2000);
      addTearDown(t.view.reset);
      await t.pumpWidget(MaterialApp(home: S28(chat: c)));
      await settle(t);
      ScrollPosition pos() =>
          t.state<ScrollableState>(find.descendant(of: find.byType(ListView).first, matching: find.byType(Scrollable)).first).position;
      expect(pos().pixels, pos().maxScrollExtent, reason: 'mở ra là ở đáy');
      expect(find.text('hỏi 0').hitTestable(), findsNothing);
      double jumpOpacity() => t
          .widget<AnimatedOpacity>(find.ancestor(of: find.byKey(const Key('s28-jump')), matching: find.byType(AnimatedOpacity)))
          .opacity;
      expect(jumpOpacity(), 0, reason: 'đang ở đáy thì ẩn');

      pos().jumpTo(0);
      await settle(t);
      expect(find.text('hỏi 0').hitTestable(), findsOneWidget);
      expect(jumpOpacity(), 1);

      await t.tap(find.byKey(const Key('s28-jump')));
      await settle(t);
      expect(pos().pixels, pos().maxScrollExtent, reason: 'nút đưa tới đáy thật');
      expect(find.textContaining('trả lời 59').hitTestable(), findsOneWidget);
      expect(jumpOpacity(), 0);
    });

    testWidgets('S50 Xoá toàn bộ lịch sử + xác nhận làm trống list', (t) async {
      store.sessionList = three();
      await pumpApp(t, S50(chat: make()));
      await t.tap(find.byTooltip('Tuỳ chọn lịch sử'));
      await settle(t);
      await t.tap(find.text('Xoá toàn bộ lịch sử'));
      await settle(t);
      expect(find.text('Xoá toàn bộ lịch sử trò chuyện?'), findsOneWidget);
      await t.tap(find.text('Xoá'));
      await settle(t);
      expect(store.deletedAll, isTrue);
      expect(find.text('Chưa có cuộc trò chuyện nào.'), findsOneWidget);
      expect(find.text('Xoá toàn bộ lịch sử'), findsNothing);
    });

    testWidgets('S50 rỗng', (t) async {
      await pumpApp(t, S50(chat: make()));
      expect(find.text('Chưa có cuộc trò chuyện nào.'), findsOneWidget);
      expect(find.text('Xoá toàn bộ lịch sử'), findsNothing);
    });

    testWidgets('S50 lỗi tải, Thử lại tải lại được', (t) async {
      store.listError = Exception('mạng');
      await pumpApp(t, S50(chat: make()));
      expect(find.text('Thử lại'), findsOneWidget);
      expect(t.takeException(), isNull);
      store.listError = null;
      store.sessionList = three();
      await t.tap(find.text('Thử lại'));
      await settle(t);
      expect(find.text('Tiêu đề a'), findsOneWidget);
    });

    testWidgets('S50 mặc định (không Supabase) hiện lỗi chứ không văng', (t) async {
      await pumpApp(t, const S50());
      expect(find.text('Thử lại'), findsOneWidget);
      expect(t.takeException(), isNull);
    });

    testWidgets('S50 mở từ màn khác (Tôi) thì back lùi về đó, không bật sheet Trợ lý', (t) async {
      store.sessionList = three();
      await pumpApp(t, const Scaffold(body: Text('Tôi')));
      t.state<NavigatorState>(find.byType(Navigator)).push(MaterialPageRoute(builder: (_) => S50(chat: make())));
      await settle(t);
      await t.tap(find.byTooltip('Quay lại'));
      await settle(t);
      expect(find.text('Tôi'), findsOneWidget);
      expect(find.text('ROUTE s28'), findsNothing);
    });

    testWidgets('S50 là màn gốc thì back mở s28', (t) async {
      store.sessionList = three();
      await pumpApp(t, S50(chat: make()));
      await t.tap(find.byTooltip('Quay lại'));
      await settle(t);
      expect(find.text('ROUTE s28'), findsOneWidget);
    });
  });
}
