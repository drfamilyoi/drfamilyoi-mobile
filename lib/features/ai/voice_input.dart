// Nhận giọng nói tiếng Việt cho S28 (DFOI-45 AC2). Chữ nhận được đổ vào ô
// nhập; người dùng xem lại rồi tự bấm gửi — không tự gửi.
import 'package:flutter/services.dart';
import 'package:speech_to_text/speech_to_text.dart';

class VoiceInput {
  final SpeechToText _stt = SpeechToText();

  /// SpeechToText là singleton và chỉ nhận listener ở lần initialize đầu
  /// tiên, nên callback đi qua field này thay vì closure của từng lần gọi.
  void Function()? _onDone;
  int _attempt = 0;

  /// false khi máy không có dịch vụ nhận giọng nói hoặc người dùng từ chối
  /// quyền micro. [onDone] chạy khi ngừng nghe vì bất kỳ lý do gì.
  /// [onLevel] nhận độ to của giọng, đã chuẩn hoá về 0–1, để vẽ sóng âm.
  Future<bool> start({
    required void Function(String words) onWords,
    required void Function() onDone,
    void Function(double level)? onLevel,
  }) async {
    final attempt = ++_attempt;
    try {
      _onDone = onDone;
      final ok = await _stt.initialize(
        onStatus: (s) {
          if (s == SpeechToText.doneStatus || s == SpeechToText.notListeningStatus) _onDone?.call();
        },
        onError: (_) => _onDone?.call(),
      );
      if (!ok || attempt != _attempt) return false;
      await _stt.listen(
        onResult: (r) {
          if (attempt == _attempt) onWords(r.recognizedWords);
        },
        // Android báo dB khoảng -2 (im) tới 10 (nói to).
        onSoundLevelChange: onLevel == null ? null : (db) => onLevel(((db + 2) / 12).clamp(0.0, 1.0)),
        listenOptions: SpeechListenOptions(
          localeId: 'vi_VN',
          listenMode: ListenMode.dictation,
          partialResults: true,
          cancelOnError: true,
          pauseFor: const Duration(seconds: 3),
          listenFor: const Duration(seconds: 60),
        ),
      );
      return true;
    } on Exception {
      return false;
    }
  }

  Future<void> stop() async {
    if (!_stt.isListening) _attempt++;
    try {
      await _stt.stop();
    } on PlatformException {
      _onDone?.call();
    }
  }
}

/// Một bộ nhận giọng nói cho cả app (SpeechToText bên dưới cũng là singleton).
final voiceInput = VoiceInput();
