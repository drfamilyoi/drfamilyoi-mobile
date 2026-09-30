// Hội thoại của S28. Nằm ngoài widget vì TabShell là PageView (trang cách 2
// tab bị huỷ) và go('s28') dựng TabShell mới.
//
// ponytail: chỉ trong bộ nhớ, mở lại app là trống. UC-44 (lịch sử) nạp/ghi ở
// đây, cần bảng mới — xem spec 2026-09-30-s28-ai-chat-design.md.
import 'package:flutter/foundation.dart';

import 'ai_chat_api.dart';

class AiChatController extends ChangeNotifier {
  /// Giới hạn của BE (`ChatMessage.MAX_MESSAGES`).
  static const maxTurns = 20;

  AiChatController({AiChatApi? api}) : _api = api ?? AiChatApi();

  final AiChatApi _api;
  final List<AiTurn> _turns = [];
  bool _sending = false;

  /// Tăng mỗi lần [clear]; câu trả lời về sau đó thuộc phiên cũ và bị bỏ.
  int _generation = 0;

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

  /// Đăng xuất gọi — hội thoại không được sống sang tài khoản khác.
  void clear() {
    _turns.clear();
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
      _turns.add(AiTurn.assistant(r));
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
}

/// Một hội thoại cho cả app.
final aiChat = AiChatController();
