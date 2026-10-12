// Một cuộc trò chuyện đang mở, dùng chung cho p19 (dược sĩ, DFOI-29) và S33 (bệnh nhân, DFOI-48).
// "Thời gian thực" theo DFOI-48: push FCM báo có tin thì tải ngay; màn đang mở thì cứ 5 giây tải
// lại một lần, vì FCM không chắc tới. Tin gửi đi hiện ngay (đang gửi…), lỗi thì giữ lại để chạm
// gửi lại với CÙNG id — máy chủ không bao giờ tạo tin thứ hai.
import 'dart:async';

import 'package:flutter/foundation.dart';

import 'consultation_actions.dart' show cons008;
import 'consultation_api.dart';

class ChatPoller extends ChangeNotifier {
  final ConsultationApi api;
  final String sessionId;
  final Duration interval;
  final Stream<String>? pushes;

  ConsultSession? session;
  String? role; // PATIENT | PHARMACIST
  final List<ChatMessage> messages = [];
  ConsultationException? error;
  bool loading = true;

  Timer? _timer;
  StreamSubscription<String>? _sub;
  bool _busy = false;
  bool _again = false; // có push tới giữa lúc đang tải: tải lại ngay khi xong
  bool _started = false;
  bool _disposed = false;
  DateTime? _since; // createdAt của tin mới nhất máy chủ đã trả

  ChatPoller(this.api, this.sessionId, {this.interval = const Duration(seconds: 5), this.pushes});

  bool get canSend => session?.active == true;

  /// Phiên đã đóng hẳn: không còn gì mới để hỏi. PENDING (chờ dược sĩ nhận) vẫn phải hỏi tiếp.
  bool get finished => const {'COMPLETED', 'CANCELLED', 'REJECTED', 'EXPIRED'}.contains(session?.status);

  String? get myId => session == null ? null : (role == 'PHARMACIST' ? session!.pharmacistId : session!.patientId);

  bool mine(ChatMessage m) => m.senderId == myId;

  Future<void> start() async {
    if (_started) return;
    _started = true;
    _sub = pushes?.where((id) => id == sessionId).listen((_) => refresh());
    await refresh();
    if (!_disposed && !finished) _timer = Timer.periodic(interval, (_) => refresh());
  }

  Future<void> refresh() async {
    if (_disposed) return;
    if (_busy) {
      _again = true;
      return;
    }
    _busy = true;
    try {
      final t = await api.thread(sessionId, after: _since);
      session = t.session;
      role = t.role;
      for (final m in t.messages) {
        _put(m);
        if (_since == null || m.createdAt.isAfter(_since!)) _since = m.createdAt;
      }
      error = null;
      // Phiên đã xong thì không còn gì mới để hỏi (DFOI-49 AC2): thôi lặp.
      if (finished) _timer?.cancel();
    } on ConsultationException catch (e) {
      error = e;
    } finally {
      _busy = false;
      loading = false;
      _notify();
      if (_again && !_disposed) {
        _again = false;
        await refresh();
      }
    }
  }

  /// Phiên vừa đổi từ bên ngoài (p19 bấm kết thúc): áp ngay, khỏi chờ lượt tải.
  void applySession(ConsultSession s) {
    session = s;
    if (finished) _timer?.cancel();
    _notify();
  }

  /// [retryOf]: tin đã lỗi, gửi lại đúng id và nội dung của nó.
  Future<void> send(String text, {ChatMessage? retryOf}) async {
    final content = retryOf?.content ?? text.trim();
    if (content.isEmpty) return;
    if (!canSend) {
      error = const ConsultationException(409, cons008);
      _notify();
      return;
    }
    final id = retryOf?.id ?? newMessageId();
    final at = retryOf?.createdAt ?? DateTime.now();
    _put(ChatMessage(id, myId ?? '', content, at, SendState.sending));
    _notify();
    try {
      _put(await api.send(sessionId, id, content));
    } on ConsultationException catch (e) {
      _put(ChatMessage(id, myId ?? '', content, at, SendState.failed));
      error = e;
      if (e.status == 409) await refresh(); // phiên vừa kết thúc ở phía bên kia
    }
    _notify();
  }

  /// Bản của máy chủ thay bản đang gửi/lỗi cùng id; thứ tự theo giờ, tin chưa gửi được nằm cuối.
  void _put(ChatMessage m) {
    final i = messages.indexWhere((x) => x.id == m.id);
    if (i >= 0) {
      if (messages[i].state == SendState.sent && m.state != SendState.sent) return;
      messages[i] = m;
    } else {
      messages.add(m);
    }
    messages.sort((a, b) {
      final pa = a.state == SendState.sent ? 0 : 1, pb = b.state == SendState.sent ? 0 : 1;
      if (pa != pb) return pa - pb;
      final t = a.createdAt.compareTo(b.createdAt);
      return t != 0 ? t : a.id.compareTo(b.id);
    });
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    _sub?.cancel();
    super.dispose();
  }
}
