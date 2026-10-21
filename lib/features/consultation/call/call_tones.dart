import 'package:flutter/services.dart';

/// Âm báo cuộc gọi tư vấn (DFOI-303), phát bằng MediaPlayer native (`CallTones.java`, đăng ký ở
/// MainActivity). Lỗi kênh (flutter test, nền tảng khác) bỏ qua: âm báo không bao giờ làm hỏng
/// cuộc gọi.
class CallTones {
  CallTones._();
  static const channel = MethodChannel('drfamilyoi/call_tones');

  /// Người gọi: tút chờ, lặp tới [stop].
  static Future<void> ringback() => _call('ringback');

  /// Người được gọi: chuông máy (hoặc rung khi máy đang rung/im lặng), lặp tới [stop].
  static Future<void> ringtone() => _call('ringtone');

  static Future<void> stop() => _call('stop');

  static Future<void> _call(String method) async {
    try {
      await channel.invokeMethod<void>(method);
    } catch (_) {}
  }
}
