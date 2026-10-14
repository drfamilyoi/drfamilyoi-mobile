import 'package:flutter/widgets.dart';
import 'package:zego_express_engine/zego_express_engine.dart';

import 'call_models.dart';

/// Những gì engine báo ngược lên [CallController].
class CallEngineEvents {
  /// Luồng của bên kia vừa xuất hiện / biến mất.
  final void Function() remoteJoined, remoteLeft;

  /// Chất lượng mạng của một người ('' = chính mình) xấu hay không.
  final void Function(String user, bool weak) quality;

  /// Khung video (của mình / bên kia) vừa dựng xong.
  final void Function() viewsChanged;
  const CallEngineEvents({
    required this.remoteJoined,
    required this.remoteLeft,
    required this.quality,
    required this.viewsChanged,
  });
}

/// Ranh giới với SDK: SDK không chạy được trong `flutter test`, nên cả máy trạng thái nằm ở
/// [CallController] và test thay engine bằng bản giả.
abstract class CallEngine {
  /// Vào phòng và phát luồng của mình. false = loginRoom thất bại.
  Future<bool> join(CallInfo info, {required bool video, required CallEngineEvents events});
  Future<void> setMic(bool on);
  Future<void> setCamera(bool on);

  /// Thoại thôi: tắt camera, dừng preview, giữ cuộc gọi.
  Future<void> voiceOnly();

  /// Rời phòng và huỷ engine. Gọi được nhiều lần.
  Future<void> leave();
  Widget? get localView;
  Widget? get remoteView;
}

/// ZegoExpressEngine chỉ bằng token: không AppSign trong app (yêu cầu bảo mật của DFOI-255).
class ZegoCallEngine implements CallEngine {
  @override
  Widget? localView, remoteView;
  int? _localId, _remoteId;
  String? _room, _remoteStream;
  bool _video = false, _left = false, _created = false;

  @override
  Future<bool> join(CallInfo info, {required bool video, required CallEngineEvents events}) async {
    try {
      return await _join(info, video, events);
    } catch (_) {
      return false; // engine đã huỷ giữa chừng, lỗi kênh native…: cùng là CONS_013
    }
  }

  Future<bool> _join(CallInfo info, bool video, CallEngineEvents events) async {
    _video = video;
    _room = info.roomId;
    await ZegoExpressEngine.createEngineWithProfile(ZegoEngineProfile(info.appId, ZegoScenario.Default));
    _created = true;
    if (_left) {
      // leave() chạy trong lúc đang tạo engine và đã bỏ qua vì chưa có gì để huỷ.
      await ZegoExpressEngine.destroyEngine();
      return false;
    }
    final own = '${info.roomId}_${info.userId}';
    ZegoExpressEngine.onRoomStreamUpdate = (room, type, streams, _) {
      for (final s in streams) {
        if (s.streamID == own) continue;
        if (type == ZegoUpdateType.Add) {
          _play(s.streamID, events);
          events.remoteJoined();
        } else if (s.streamID == _remoteStream) {
          events.remoteLeft();
        }
      }
    };
    ZegoExpressEngine.onNetworkQuality = (user, up, down) {
      bool bad(ZegoStreamQualityLevel q) => q == ZegoStreamQualityLevel.Bad || q == ZegoStreamQualityLevel.Die;
      events.quality(user, bad(up) || bad(down));
    };
    final engine = ZegoExpressEngine.instance;
    // Thoại: loa trong như gọi điện; video: loa ngoài.
    await engine.setAudioRouteToSpeaker(video);
    final login = await engine.loginRoom(info.roomId, ZegoUser(info.userId, info.userId),
        config: ZegoRoomConfig(0, true, info.token));
    if (login.errorCode != 0 || _left) return false;
    if (video) {
      localView = await engine.createCanvasView((id) {
        _localId = id;
        if (!_left) engine.startPreview(canvas: ZegoCanvas.view(id));
      });
      events.viewsChanged();
    } else {
      await engine.enableCamera(false);
    }
    await engine.startPublishingStream(own);
    return !_left;
  }

  Future<void> _play(String stream, CallEngineEvents events) async {
    if (_remoteStream != null || _left) return;
    _remoteStream = stream;
    final engine = ZegoExpressEngine.instance;
    if (!_video) {
      await engine.startPlayingStream(stream);
      return;
    }
    remoteView = await engine.createCanvasView((id) {
      _remoteId = id;
      if (!_left) engine.startPlayingStream(stream, canvas: ZegoCanvas.view(id));
    });
    events.viewsChanged();
  }

  @override
  Future<void> setMic(bool on) => ZegoExpressEngine.instance.muteMicrophone(!on);

  @override
  Future<void> setCamera(bool on) => ZegoExpressEngine.instance.enableCamera(on);

  @override
  Future<void> voiceOnly() async {
    final engine = ZegoExpressEngine.instance;
    await engine.enableCamera(false);
    await engine.stopPreview();
    // ponytail: luồng video của bên kia vẫn về, chỉ không hiện. Muốn tiết kiệm băng thông thì
    // mutePlayStreamVideo — chưa cần cho một cuộc tư vấn ngắn.
  }

  @override
  Future<void> leave() async {
    if (_left) return;
    _left = true;
    ZegoExpressEngine.onRoomStreamUpdate = null;
    ZegoExpressEngine.onNetworkQuality = null;
    if (!_created) return;
    try {
      final engine = ZegoExpressEngine.instance;
      for (final id in [_localId, _remoteId]) {
        if (id != null) await engine.destroyCanvasView(id);
      }
      if (_room != null) await engine.logoutRoom(_room);
    } finally {
      await ZegoExpressEngine.destroyEngine();
    }
  }
}
