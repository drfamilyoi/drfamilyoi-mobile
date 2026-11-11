// DFOI-367: nhật ký cuộc gọi của phiên đang mở, hỏi lại mỗi 5 giây như tin nhắn.
import 'dart:async';

import 'package:flutter/foundation.dart';

import 'call_models.dart';

class CallLogController extends ChangeNotifier {
  final Future<CallLog> Function() load;
  CallLog log = CallLog.empty;
  Timer? _timer;
  bool _busy = false, _disposed = false, _visible = true;
  final Duration every;

  CallLogController(this.load, {this.every = const Duration(seconds: 5)}) {
    _timer = Timer.periodic(every, (_) => refresh());
    refresh();
  }

  /// Màn bị che hoặc app chạy nền: dừng hỏi; hiện lại: hỏi ngay rồi chạy tiếp.
  void setVisible(bool visible) {
    if (visible == _visible || _disposed) return;
    _visible = visible;
    _timer?.cancel();
    _timer = null;
    if (visible) {
      _timer = Timer.periodic(every, (_) => refresh());
      refresh();
    }
  }

  /// Lỗi bỏ qua: nhật ký chỉ để xem, không được làm hỏng màn chat.
  Future<void> refresh() async {
    if (_busy || _disposed) return;
    _busy = true;
    try {
      final next = await load();
      if (_disposed) return;
      log = next;
      notifyListeners();
    } catch (_) {
    } finally {
      _busy = false;
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    super.dispose();
  }
}
