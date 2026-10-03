import 'dart:async';

import 'package:drfamilyoi_mobile_pharmacist/features/ai/ai_chat_api.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/ai/ai_chat_controller.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/ai/ai_chat_store.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeApi extends AiChatApi {
  _FakeApi(this.handler) : super(accessToken: () => 'tok');
  final Future<AiReply> Function(List<AiTurn> turns) handler;
  @override
  Future<AiReply> send(List<AiTurn> turns) => handler(turns);
}

Future<AiReply> _ok(List<AiTurn> _) async => const AiReply(reply: 'trả lời');

AiChatSession _s(String id) => AiChatSession(
    id: id, title: 't', preview: null, messageCount: 2, updatedAt: DateTime(2026));

class _FakeStore extends AiChatStore {
  List<AiChatSession> sessionList = [];
  Map<String, List<AiTurn>> msgs = {};
  final created = <String>[];
  final saved = <(String, String, String)>[]; // sessionId, question, reply
  final deleted = <String>[];
  bool deletedAll = false;
  Object? listError, messagesError, saveError;
  Completer<void>? createGate; // nếu có, createSession chờ nó
  Completer<void>? listGate; // nếu có, list chờ nó (rồi trả sessionList lúc gọi)
  int _n = 0;

  @override
  Future<List<AiChatSession>> list() async {
    if (listError != null) throw listError!;
    final snapshot = List.of(sessionList);
    await listGate?.future;
    return snapshot;
  }

  @override
  Future<List<AiTurn>> messages(String id) async {
    if (messagesError != null) throw messagesError!;
    return msgs[id] ?? [];
  }

  @override
  Future<String> createSession(String title) async {
    await createGate?.future;
    created.add(title);
    return 's${++_n}';
  }

  @override
  Future<void> saveExchange(String id, String q, AiReply r) async {
    if (saveError != null) throw saveError!;
    saved.add((id, q, r.reply));
  }

  @override
  Future<void> delete(String id) async => deleted.add(id);

  @override
  Future<void> deleteAll() async => deletedAll = true;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _FakeStore store;
  AiChatController make([Future<AiReply> Function(List<AiTurn>)? h]) =>
      AiChatController(api: _FakeApi(h ?? _ok), store: store);

  setUp(() => store = _FakeStore());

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

  test('lỗi ghi không đổi lượt, lần ghi sau vẫn chạy', () async {
    final c = make();
    store.saveError = Exception('rls');
    await c.send('a');
    await c.saving;
    expect(c.turns.length, 2);
    expect(c.turns.last.error, isNull);
    store.saveError = null;
    await c.send('b');
    await c.saving;
    expect(store.saved.map((e) => e.$2), ['b']);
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
}
