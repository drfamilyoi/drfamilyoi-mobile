import 'dart:async';

import 'package:flutter/foundation.dart';

import 'call_engine.dart';
import 'call_models.dart';
import 'call_tones.dart';

enum CallPhase { connecting, ringing, connected, ended }

/// Các màn đang mở (đổ chuông hoặc đang gọi) theo id cuộc gọi: push `CALL_ENDED` đóng đúng màn đó.
class CallRegistry {
  CallRegistry._();
  static final _open = <String, void Function(String message)>{};

  static void register(String callId, void Function(String message) close) => _open[callId] = close;
  static void unregister(String callId, void Function(String message) close) {
    if (_open[callId] == close) _open.remove(callId);
  }

  static bool isOpen(String callId) => _open.containsKey(callId);
  static bool get busy => _open.isNotEmpty;

  /// Bên kia gác máy / cuộc gọi đã xong ở máy chủ / máy khác của mình đã nghe ([answeredElsewhereMessage]).
  static void close(String? callId, [String message = callOverMessage]) => _open[callId]?.call(message);
}

/// Máy trạng thái của một cuộc gọi: đang vào phòng → đổ chuông → đã kết nối → kết thúc.
/// Không có gì ở đây chạm SDK trực tiếp ([CallEngine]) hay mạng trực tiếp ([CallBackend]).
class CallController extends ChangeNotifier {
  final CallLaunch launch;
  final CallBackend backend;
  final CallEngine engine;

  /// Bên kia chưa vào sau chừng này kể từ lúc bắt đầu: CONS_013 (AC5).
  final Duration ringTimeout;

  CallController({
    required this.launch,
    required this.backend,
    required this.engine,
    this.ringTimeout = const Duration(seconds: 45),
  })  : video = launch.info.video,
        cameraOn = launch.info.video,
        speakerOn = launch.info.video;

  CallPhase phase = CallPhase.connecting;
  bool micOn = true;
  bool video, cameraOn;

  /// Loa ngoài (true) hay loa trong; giữ qua tắt mic/camera và "Chỉ thoại".
  bool speakerOn;

  /// Lúc luồng của bên kia xuất hiện — chỉ để hiện đồng hồ, không bao giờ gửi lên máy chủ.
  DateTime? connectedAt;

  /// Câu báo khi kết thúc vì lỗi / bên kia rời; null khi người dùng tự gác máy.
  String? endMessage;
  final _weak = <String>{};
  Timer? _timeout;
  bool _started = false;

  String get callId => launch.info.callId;
  bool get ended => phase == CallPhase.ended;

  /// CONS_014: mình hoặc bên kia đang mạng yếu.
  bool get weakNetwork => _weak.isNotEmpty;

  Future<void> start() async {
    if (_started || ended) return;
    _started = true;
    if (launch.outgoing) unawaited(CallTones.ringback());
    CallRegistry.register(callId, remoteEnded);
    _timeout = Timer(ringTimeout, () => _finish(callFailedMessage));
    final ok = await engine.join(
      launch.info,
      video: video,
      speaker: speakerOn,
      events: CallEngineEvents(
        remoteJoined: _remoteJoined,
        remoteLeft: () => _finish(callOverMessage),
        quality: _quality,
        viewsChanged: _changed,
      ),
    );
    if (ended) return;
    if (!ok) return _finish(callFailedMessage);
    // Bấm loa trong lúc join còn đang chờ thì engine chưa nhận: áp lại sau khi vào phòng.
    unawaited(engine.setSpeaker(speakerOn).catchError((_) {}));
    if (phase == CallPhase.connecting) {
      phase = CallPhase.ringing;
      notifyListeners();
    }
  }

  void _remoteJoined() {
    if (ended || phase == CallPhase.connected) return;
    _timeout?.cancel();
    unawaited(CallTones.stop());
    phase = CallPhase.connected;
    connectedAt = DateTime.now();
    notifyListeners();
  }

  void _quality(String user, bool weak) {
    if (ended) return;
    final changed = weak ? _weak.add(user) : _weak.remove(user);
    if (changed) notifyListeners();
  }

  void _changed() {
    if (!ended) notifyListeners();
  }

  // Đổi trạng thái thiết bị không bao giờ làm rơi cuộc gọi (AC3): lỗi của SDK ở đây bị bỏ qua.
  Future<void> toggleMic() async {
    if (ended) return;
    micOn = !micOn;
    notifyListeners();
    await engine.setMic(micOn).catchError((_) {});
  }

  Future<void> toggleSpeaker() async {
    if (ended) return;
    speakerOn = !speakerOn;
    notifyListeners();
    await engine.setSpeaker(speakerOn).catchError((_) {});
  }

  Future<void> toggleCamera() async {
    if (ended || !video) return;
    cameraOn = !cameraOn;
    notifyListeners();
    await engine.setCamera(cameraOn).catchError((_) {});
  }

  Future<void> switchToVoice() async {
    if (ended || !video) return;
    video = false;
    cameraOn = false;
    notifyListeners();
    await engine.voiceOnly().catchError((_) {});
    if (ended) return;
    await engine.setSpeaker(speakerOn).catchError((_) {}); // SDK có thể đổi đường âm thanh khi video dừng
  }

  void hangUp() => _finish(null);

  /// Push `CALL_ENDED`: bên kia gác máy hoặc máy chủ đã đóng cuộc gọi.
  void remoteEnded([String message = callOverMessage]) => _finish(message);

  /// Mọi đường ra đều qua đây, đúng một lần: `/end` (không chờ, bỏ qua lỗi) rồi rời phòng.
  void _finish(String? message) {
    if (ended) return;
    phase = CallPhase.ended;
    endMessage = message;
    _timeout?.cancel();
    unawaited(CallTones.stop());
    CallRegistry.unregister(callId, remoteEnded);
    unawaited(backend.endCall(callId).catchError((_) {}));
    unawaited(engine.leave().catchError((_) {}));
    notifyListeners();
  }

  @override
  void dispose() {
    _finish(null);
    super.dispose();
  }
}
