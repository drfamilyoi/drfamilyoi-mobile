// Hội thoại của S28. Nằm ngoài widget vì TabShell là PageView (trang cách 2
// tab bị huỷ) và go('s28') dựng TabShell mới.
//
// Lịch sử lưu trên Supabase qua AiChatStore (migrations/033, DFOI-222): nạp
// phiên mới nhất lúc mở app, mỗi cặp hỏi–đáp thành công được ghi nối đuôi.
import 'package:flutter/foundation.dart';

import 'ai_chat_api.dart';
import 'ai_chat_store.dart';

class AiChatController extends ChangeNotifier {
  /// Giới hạn của BE (`ChatMessage.MAX_MESSAGES`).
  static const maxTurns = 20;

  AiChatController({AiChatApi? api, AiChatStore? store})
      : _api = api ?? AiChatApi(),
        _store = store ?? AiChatStore();

  final AiChatApi _api;
  final AiChatStore _store;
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

  /// Số phiên đã lưu (cho dòng ở S28).
  int get sessionCount => _sessionCount;

  List<AiTurn> get turns => List.unmodifiable(_turns);
  bool get sending => _sending;

  /// Chỉ lượt cuối, và chỉ khi nó là lượt user gửi hỏng.
  bool get canRetry => !_sending && _turns.isNotEmpty && _turns.last.error != null;

  Future<void> send(String text) async {
    final q = text.trim();
    if (q.isEmpty || _sending) return;
    _turns.add(AiTurn.user(q));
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
      final all = await _store.list();
      if (gen != _generation) return;
      _sessionCount = all.length + (_created - created0);
      if (all.isNotEmpty && _turns.isEmpty && _conv.id == null) {
        final id = all.first.id;
        final msgs = await _store.messages(id);
        if (gen != _generation) return;
        if (_turns.isEmpty && _conv.id == null) {
          _turns.addAll(msgs);
          _conv.id = id;
        }
      }
      notifyListeners();
    } catch (e) {
      debugPrint('AiChatController.load: $e');
    }
  }

  /// Cho S50. Lỗi giao cho màn hiển thị.
  Future<List<AiChatSession>> sessions() async {
    final all = await _store.list();
    _sessionCount = all.length;
    notifyListeners();
    return all;
  }

  /// Mở phiên [id]. False (không đổi gì) khi đang gửi hoặc nạp lỗi.
  Future<bool> open(String id) async {
    if (_sending) return false;
    final gen = _generation;
    try {
      final msgs = await _store.messages(id);
      if (gen != _generation || _sending) return false;
      _turns
        ..clear()
        ..addAll(msgs);
      _conv = _Conv()..id = id;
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
    if (_sessionCount > 0) _sessionCount--;
    if (id == _conv.id) {
      newSession();
    } else {
      notifyListeners();
    }
  }

  Future<void> deleteAll() async {
    await _store.deleteAll();
    _sessionCount = 0;
    newSession();
    notifyListeners();
  }

  /// Đăng xuất gọi — hội thoại không được sống sang tài khoản khác.
  void clear() {
    _turns.clear();
    _conv = _Conv();
    _account++;
    _sessionCount = 0;
    _loaded = false;
    _sending = false;
    _generation++;
    notifyListeners();
  }

  Future<void> _ask() async {
    final gen = _generation;
    _sending = true;
    notifyListeners();
    final ok = [for (final t in _turns) if (t.error == null) t];
    final body = ok.length > maxTurns ? ok.sublist(ok.length - maxTurns) : ok;
    try {
      final r = await _api.send(body);
      if (gen != _generation) return;
      final question = _turns.last.text;
      _turns.add(AiTurn.assistant(r));
      _enqueueSave(_conv, question, r);
    } on AiChatException catch (e) {
      if (gen != _generation) return;
      _turns.last = AiTurn.user(_turns.last.text, error: e.message);
    } finally {
      if (gen == _generation) {
        _sending = false;
        notifyListeners();
      }
    }
  }

  /// Lần ghi đi theo hội thoại [conv] lúc gửi, không theo hội thoại đang mở:
  /// mở phiên khác / newSession không làm nó lạc sang phiên khác.
  void _enqueueSave(_Conv conv, String question, AiReply reply) {
    final account = _account;
    _saving = _saving.then((_) async {
      if (account != _account) return; // đã đăng xuất
      try {
        if (conv.id == null) {
          final id = await _store.createSession(question);
          if (account != _account) return;
          conv.id = id;
          _sessionCount++;
          _created++;
          notifyListeners();
        }
        if (account != _account) return;
        await _store.saveExchange(conv.id!, question, reply);
      } catch (e) {
        debugPrint('AiChatController.save: $e');
      }
    });
  }
}

/// Hội thoại đang mở; [id] null cho tới khi lần ghi đầu tạo phiên.
class _Conv {
  String? id;
}

/// Một hội thoại cho cả app.
final aiChat = AiChatController();
