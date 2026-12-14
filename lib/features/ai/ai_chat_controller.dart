// Hội thoại của S28. Nằm ngoài widget vì TabShell là PageView (trang cách 2
// tab bị huỷ) và go('s28') dựng TabShell mới.
//
// Lịch sử lưu trên Supabase qua AiChatStore (migrations/033, DFOI-222): nạp
// phiên mới nhất lúc mở app, mỗi cặp hỏi–đáp thành công được ghi nối đuôi.
import 'package:flutter/foundation.dart';

import '../../core/request_id.dart';
import 'ai_chat_api.dart';
import 'ai_chat_store.dart';
import 'ai_quota.dart';

class AiChatController extends ChangeNotifier {
  /// Giới hạn của BE (`ChatMessage.MAX_MESSAGES`).
  static const maxTurns = 20;

  AiChatController({AiChatApi? api, AiChatStore? store, Future<AiQuota?> Function()? quota})
      : _api = api ?? AiChatApi(),
        _store = store ?? AiChatStore(),
        _loadQuota = quota ?? loadMyAiQuota;

  final AiChatApi _api;
  final AiChatStore _store;
  final Future<AiQuota?> Function() _loadQuota;

  /// Hạn mức tin nhắn AI (DFOI-318) cho dòng dưới header S28; null = chưa đọc được.
  AiQuota? _quota;
  AiQuota? get quota => _quota;

  /// 429 hết lượt vừa nhận ở S28, chờ màn hiện hộp thoại. [takeExhausted] lấy đúng một lần.
  AiQuotaExhausted? _exhausted;
  AiQuotaExhausted? takeExhausted() {
    final e = _exhausted;
    _exhausted = null;
    return e;
  }

  /// Đọc lại hạn mức: lúc mở S28 và sau mỗi lần gửi. Lỗi thì giữ số cũ.
  Future<void> refreshQuota() async {
    final account = _account;
    final q = await _loadQuota();
    if (account != _account || q == null) return;
    _quota = q;
    notifyListeners();
  }

  /// "Giải thích thêm" ở S23/S24 (DFOI-318): một câu hỏi cố định, tính 1 tin như mọi tin khác,
  /// và vào lịch sử trò chuyện như một phiên mới — không đụng hội thoại đang mở ở S28.
  /// Ném [AiChatException] (hết lượt là [AiQuotaExhaustedException]) cho màn gọi xử lý.
  Future<AiReply> explain(String question) async {
    try {
      final r = await _sendRerouting([AiTurn.user(question)]);
      _enqueueSave(_Conv()..title = question, question, AiTurn.assistant(r));
      return r;
    } finally {
      refreshQuota();
    }
  }
  /// 502 thì gửi lại đúng một lần qua đường thứ hai của máy chủ; [onReroute] báo lúc bắt đầu.
  /// Tin hỏng đã được BE trả lại hạn mức, nên lần thử lại không tốn thêm tin.
  Future<AiReply> _sendRerouting(List<AiTurn> body, {void Function()? onReroute}) async {
    try {
      return await _api.send(body);
    } on AiChatException catch (e) {
      if (!e.reroute) rethrow;
      onReroute?.call();
      return _api.send(body, fallback: true);
    }
  }

  /// Đang gửi lại qua đường thứ hai: S28 hiện [AiChatApi.rerouting] thay cho dòng chờ.
  bool _rerouting = false;
  bool get rerouting => _rerouting;

  final List<AiTurn> _turns = [];
  bool _sending = false;
  _Conv _conv = _Conv();
  int _sessionCount = 0;
  bool _loaded = false;
  int _created = 0; // số phiên tạo từ app này, để [load] không đếm hụt

  /// Tăng mỗi lần [clear]/[newSession]; câu trả lời, lần nạp và lần ghi về sau
  /// đó thuộc phiên cũ và bị bỏ.
  int _generation = 0;

  /// Chỉ [clear] tăng: lần ghi đang chờ của tài khoản cũ không bao giờ được ghi.
  int _account = 0;

  /// Mọi lần ghi xếp một hàng: hai lượt gửi sát nhau không tạo hai phiên.
  Future<void> _saving = Future.value();

  @visibleForTesting
  Future<void> get saving => _saving;

  /// Phiên đang mở; null = hội thoại mới, chưa ghi.
  String? get sessionId => _conv.id;

  /// Tên phiên đang mở (header S28); null = hội thoại mới, chưa có câu hỏi nào.
  String? get sessionTitle => _conv.title;

  /// Số phiên đã lưu (cho dòng ở S28).
  int get sessionCount => _sessionCount;

  List<AiTurn> get turns => List.unmodifiable(_turns);

  /// Câu trả lời vừa về, S28 còn đang hiện dần. Phiên nạp từ DB thì không gõ.
  /// So theo [AiReply] vì withId/withFeedback thay AiTurn nhưng giữ reply.
  AiReply? _typing;
  bool isTyping(AiTurn t) => t.reply != null && identical(t.reply, _typing);

  /// S28 gọi khi đã hiện hết (hoặc rời màn giữa chừng). Không notify: có thể
  /// chạy trong dispose.
  void typed(AiReply r) {
    if (identical(r, _typing)) _typing = null;
  }
  bool get sending => _sending;

  /// Chỉ lượt cuối, và chỉ khi nó là lượt user gửi hỏng.
  bool get canRetry => !_sending && _turns.isNotEmpty && _turns.last.error != null;

  Future<void> send(String text) async {
    final q = text.trim();
    if (q.isEmpty || _sending) return;
    _turns.add(AiTurn.user(q));
    // Phiên mới lấy câu hỏi đầu làm tên, như createSession.
    _conv.title ??= q.length > 200 ? q.substring(0, 200) : q;
    await _ask();
  }

  Future<void> retry() async {
    if (!canRetry) return;
    _turns.last = AiTurn.user(_turns.last.text);
    await _ask();
  }

  /// Chỉ chạy lần đầu sau khi dựng/[clear]: khôi phục phiên mới nhất. Lỗi nuốt
  /// — chat vẫn dùng được. Đã có lượt (người dùng gõ trước khi nạp xong) thì
  /// không đè, chỉ cập nhật số phiên.
  Future<void> load() async {
    if (_loaded) return;
    _loaded = true;
    final gen = _generation;
    final created0 = _created;
    try {
      final (all, count) = await (_store.list(limit: 1), _store.count()).wait;
      if (gen != _generation) return;
      _sessionCount = count + (_created - created0);
      if (all.isNotEmpty && _turns.isEmpty && _conv.id == null) {
        final id = all.first.id;
        final msgs = await _store.messages(id);
        if (gen != _generation) return;
        if (_turns.isEmpty && _conv.id == null) {
          _turns.addAll(msgs);
          _conv
            ..id = id
            ..title = all.first.title;
        }
      }
      notifyListeners();
    } catch (e) {
      debugPrint('AiChatController.load: $e');
    }
  }

  /// Cho S50. Lỗi giao cho màn hiển thị.
  Future<void> refreshHistory() async {
    if (_sending) return;
    final gen = _generation, id = _conv.id;
    await _saving;
    if (gen != _generation || _sending || id != _conv.id) return;
    final original = List<AiTurn>.of(_turns);
    final count = await _store.count();
    if (gen != _generation || _sending || id != _conv.id) return;
    final messages = id == null ? null : await _store.messages(id);
    if (gen != _generation || _sending || id != _conv.id ||
        _turns.length != original.length ||
        (original.isNotEmpty && !identical(original.last, _turns.last))) {
      return;
    }
    var changed = _sessionCount != count;
    _sessionCount = count;
    if (messages != null && _voting.isEmpty && !_turns.any((t) => t.error != null || (t.reply != null && t.id == null))) {
      final next = [for (final message in messages)
        if (message.id != null && original.any((t) => t.id == message.id))
          original.firstWhere((t) => t.id == message.id).withFeedback(message.feedback)
        else message,
      ];
      Object signature(AiTurn t) => (t.role, t.text, t.id,
          t.feedback?.vote, t.feedback?.reason, t.feedback?.note);
      if (!listEquals(original.map(signature).toList(), next.map(signature).toList())) {
        _turns..clear()..addAll(next);
        changed = true;
      }
    }
    if (changed) notifyListeners();
  }

  /// Một trang cho S50; trang đầu ([before] null) đọc lại cả số phiên.
  Future<List<AiChatSession>> sessions({DateTime? before}) async {
    final page = await _store.list(before: before);
    if (before == null) {
      _sessionCount = await _store.count();
      notifyListeners();
    }
    return page;
  }

  /// Mở phiên [id]. False (không đổi gì) khi đang gửi hoặc nạp lỗi.
  Future<bool> open(String id, {String? title}) async {
    if (_sending) return false;
    final gen = _generation;
    try {
      final msgs = await _store.messages(id);
      if (gen != _generation || _sending) return false;
      _turns
        ..clear()
        ..addAll(msgs);
      _conv = _Conv()
        ..id = id
        ..title = title;
      notifyListeners();
      return true;
    } catch (e) {
      debugPrint('AiChatController.open: $e');
      return false;
    }
  }

  /// Hội thoại mới (AC3). Đang gửi thì bỏ qua.
  void newSession() {
    if (_sending) return;
    _turns.clear();
    _conv = _Conv(); // lần ghi đang chờ vẫn vào phiên của nó
    _generation++;
    notifyListeners();
  }

  /// Xoá một phiên; nếu là phiên đang mở thì thành hội thoại mới. Đang gửi thì
  /// giữ nguyên lượt đang hiển thị (lần ghi sau vào phiên đã xoá sẽ lỗi, nuốt).
  /// Lỗi giao cho S50.
  Future<void> deleteSession(String id) async {
    await _store.delete(id);
    _pendingHistory.removeWhere((item) => item.conv.id == id);
    if (_pendingHistory.isEmpty) _historySaveFailed = false;
    if (_sessionCount > 0) _sessionCount--;
    if (id == _conv.id) {
      newSession();
    } else {
      notifyListeners();
    }
  }

  Future<void> deleteAll() async {
    await _store.deleteAll();
    _pendingHistory.clear();
    _historySaveFailed = false;
    _sessionCount = 0;
    newSession();
    notifyListeners();
  }

  /// Đăng xuất gọi — hội thoại không được sống sang tài khoản khác.
  void clear() {
    _pendingHistory.clear();
    _historySaveFailed = false;
    _quota = null;
    _exhausted = null;
    _turns.clear();
    _conv = _Conv();
    _account++;
    _sessionCount = 0;
    _loaded = false;
    _sending = false;
    _generation++;
    notifyListeners();
  }

  /// 👍/👎 (DFOI-223). Bấm lại cùng nút thì bỏ phiếu. Lỗi: khôi phục rồi ném
  /// lại cho màn báo.
  Future<void> vote(AiTurn turn, String vote) {
    final cur = _byId(turn.id);
    if (cur == null || _voting.contains(cur.id)) return Future.value();
    return _setFeedback(cur, cur.feedback?.vote == vote ? null : AiFeedback(vote));
  }

  /// Lý do (và ghi chú) cho phiếu 👎.
  Future<void> setReason(AiTurn turn, String reason, {String? note}) {
    final cur = _byId(turn.id);
    if (cur == null || _voting.contains(cur.id) || cur.feedback?.vote != 'down') {
      return Future.value();
    }
    var n = note?.trim();
    if (n != null && n.length > 500) n = n.substring(0, 500);
    return _setFeedback(
        cur, AiFeedback('down', reason: reason, note: n == null || n.isEmpty ? null : n));
  }

  /// Lượt đang chờ store trả lời: hai lần bấm sát nhau mà lần đầu hỏng thì
  /// khôi phục sẽ lệch với server, nên lần sau bị bỏ. UI làm mờ nút.
  final Set<int> _voting = {};
  bool isVoting(int id) => _voting.contains(id);

  /// Lượt hiện tại theo id — widget có thể đang giữ bản cũ.
  AiTurn? _byId(int? id) {
    if (id == null) return null;
    for (final t in _turns) {
      if (t.id == id) return t;
    }
    return null;
  }

  void _replaceById(int id, AiTurn t) {
    final i = _turns.indexWhere((x) => x.id == id);
    if (i < 0) return; // đã sang phiên khác
    _turns[i] = t;
    notifyListeners();
  }

  Future<void> _setFeedback(AiTurn cur, AiFeedback? f) async {
    final id = cur.id!;
    _voting.add(id);
    _replaceById(id, cur.withFeedback(f));
    try {
      await _store.setFeedback(id, f);
    } catch (_) {
      _replaceById(id, cur);
      rethrow;
    } finally {
      _voting.remove(id);
      notifyListeners();
    }
  }

  Future<void> _ask() async {
    final gen = _generation;
    _sending = true;
    notifyListeners();
    final ok = [for (final t in _turns) if (t.error == null) t];
    final body = ok.length > maxTurns ? ok.sublist(ok.length - maxTurns) : ok;
    try {
      final r = await _sendRerouting(body, onReroute: () {
        if (gen != _generation) return;
        _rerouting = true;
        notifyListeners();
      });
      if (gen != _generation) return;
      final question = _turns.last.text;
      final turn = AiTurn.assistant(r);
      _typing = r;
      _turns.add(turn);
      _enqueueSave(_conv, question, turn);
    } on AiChatException catch (e) {
      if (gen != _generation) return;
      _turns.last = AiTurn.user(_turns.last.text, error: e.message);
      if (e is AiQuotaExhaustedException) _exhausted = e.quota;
    } finally {
      if (gen == _generation) {
        _sending = false;
        _rerouting = false;
        notifyListeners();
      }
      refreshQuota();
    }
  }

  final List<({ _Conv conv, String question, AiTurn turn, String key })> _pendingHistory = [];
  bool _historySaveFailed = false;
  bool get historySaveFailed => _historySaveFailed;

  bool historyPending(AiReply reply) => _pendingHistory.any((item) => identical(item.turn.reply, reply));

  Future<void> retryHistorySave() {
    if (!_historySaveFailed) return _saving;
    _historySaveFailed = false;
    notifyListeners();
    _flushHistory();
    return _saving;
  }

  // Retain the original conversation and exchange id when an answer is already visible.
  void _enqueueSave(_Conv conv, String question, AiTurn turn) {
    _pendingHistory.add((conv: conv, question: question, turn: turn, key: newRequestId()));
    _flushHistory();
  }

  void _flushHistory() {
    final account = _account;
    _saving = _saving.then((_) async {
      while (account == _account && !_historySaveFailed && _pendingHistory.isNotEmpty) {
        final item = _pendingHistory.first;
        final conv = item.conv;
        try {
          if (conv.id == null) {
            final id = await _store.createSession(item.question, requestId: conv.key);
            if (account != _account) return;
            conv.id = id;
            _sessionCount++;
            _created++;
            notifyListeners();
          }
          if (account != _account || !_pendingHistory.contains(item)) continue;
          final id = await _store.saveExchange(conv.id!, item.question, item.turn.reply!, exchangeId: item.key);
          if (account != _account || !_pendingHistory.remove(item)) continue;
          final i = _turns.indexWhere((turn) => identical(turn, item.turn));
          if (i >= 0) _turns[i] = item.turn.withId(id);
          notifyListeners();
        } catch (e) {
          if (account != _account) return;
          if (!_pendingHistory.contains(item)) continue;
          _historySaveFailed = true;
          debugPrint('AiChatController.save: $e');
          notifyListeners();
        }
      }
    });
  }
}

/// Hội thoại đang mở; [id] null cho tới khi lần ghi đầu tạo phiên.
class _Conv {
  final key = newRequestId();
  String? id;
  String? title;
}

/// Một hội thoại cho cả app.
final aiChat = AiChatController();
