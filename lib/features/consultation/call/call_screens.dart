// Màn cuộc gọi dùng chung cho hai phía (DFOI-56/256): bệnh nhân mở bằng MaterialPageRoute, dược sĩ
// qua route 'p22' (P22VideoCall). Một engine, một máy trạng thái; mỗi phía chỉ đổi [CallStyle].
//
// ponytail: không CallKit / ConnectionService, không foreground service. Âm báo (DFOI-303) chỉ phát
// khi app đang mở: tút chờ cho người gọi, chuông máy cho màn cuộc gọi đến (call_tones.dart).
// Trần: app ở nền / đã tắt thì "đổ chuông" bằng thông báo của push INCOMING_CALL (kênh `calls`); màn hình khoá
// đổ chuông toàn màn và giữ cuộc gọi khi app bị hệ thống dọn thì cần ConnectionService + service.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../../prototype/design.dart' show Avatar;
import '../consultation_api.dart';
import 'call_controller.dart';
import 'call_engine.dart';
import 'call_models.dart';
import 'call_notification.dart';
import 'call_tones.dart';

enum CallIcon { mic, micOff, speaker, speakerOff, camera, cameraOff, voiceOnly, hangUp, accept, phone, video }

/// Màu và icon của mỗi phía. Dược sĩ truyền bảng màu của mình (consult_room.dart).
class CallStyle {
  final Color background, panel, text, muted, danger, accept;
  final Widget Function(CallIcon icon, Color color, double size) icon;
  const CallStyle({
    required this.background,
    required this.panel,
    required this.text,
    required this.muted,
    required this.danger,
    required this.accept,
    required this.icon,
  });

  static const material = CallStyle(
    background: Color(0xFF141312),
    panel: Color(0x29F3F2F2),
    text: Color(0xFFF3F2F2),
    muted: Color(0x99F3F2F2),
    danger: Color(0xFFC01813),
    accept: Color(0xFF2E7D32),
    icon: _materialIcon,
  );

  static Widget _materialIcon(CallIcon icon, Color color, double size) => PhosphorIcon(
        switch (icon) {
          CallIcon.mic => PhosphorIconsRegular.microphone,
          CallIcon.micOff => PhosphorIconsRegular.microphoneSlash,
          CallIcon.speaker => PhosphorIconsRegular.speakerHigh,
          CallIcon.speakerOff => PhosphorIconsRegular.ear,
          CallIcon.camera => PhosphorIconsRegular.videoCamera,
          CallIcon.cameraOff => PhosphorIconsRegular.videoCameraSlash,
          CallIcon.voiceOnly => PhosphorIconsRegular.phoneCall,
          CallIcon.hangUp => PhosphorIconsRegular.phoneDisconnect,
          CallIcon.accept => PhosphorIconsRegular.phone,
          CallIcon.phone => PhosphorIconsRegular.phone,
          CallIcon.video => PhosphorIconsRegular.videoCamera,
        },
        color: color,
        size: size,
      );
}

Future<bool> requestCallPermissions(bool video) async {
  final result = await [Permission.microphone, if (video) Permission.camera].request();
  return result.values.every((s) => s.isGranted);
}

void _snack(ScaffoldMessengerState? messenger, String text) =>
    messenger?.showSnackBar(SnackBar(content: Text(text)));

/// Rời màn này dù nó có đang ở trên cùng hay không (dược sĩ có thể đang mở p20 đè lên).
void _closeRoute(BuildContext context) {
  final route = ModalRoute.of(context);
  if (route == null || !route.isActive) return;
  final navigator = Navigator.of(context);
  if (route.isCurrent) {
    navigator.pop();
  } else {
    navigator.removeRoute(route);
  }
}

bool _placing = false;

/// Nút gọi ở chat của bệnh nhân và p19. Xin quyền trước (từ chối thì chưa có cuộc gọi nào để
/// huỷ), rồi `POST …/calls`. Lỗi 403/409/503 hay mạng: snackbar, không mở màn cuộc gọi.
Future<void> placeCall(
  BuildContext context, {
  required CallBackend backend,
  required String sessionId,
  required bool video,
  required String peerName,
  String? peerAvatarUrl,
  required void Function(CallLaunch launch) open,
  Future<bool> Function(bool video)? permissions,
}) async {
  if (_placing || CallRegistry.busy) return;
  _placing = true;
  final messenger = ScaffoldMessenger.maybeOf(context);
  try {
    if (!await (permissions ?? requestCallPermissions)(video)) {
      _snack(messenger, callPermissionMessage);
      return;
    }
    final info = await backend.startCall(sessionId, video ? 'VIDEO' : 'VOICE');
    // Màn đã đóng, hoặc trong lúc chờ máy chủ có cuộc gọi đến (đang đổ chuông hay đã nghe máy): huỷ cuộc vừa tạo.
    if (!context.mounted || CallRegistry.busy) {
      unawaited(backend.endCall(info.callId).catchError((_) {}));
      return;
    }
    open(CallLaunch(info, peerName, peerAvatarUrl: peerAvatarUrl));
  } on ConsultationException catch (e) {
    _snack(messenger, e.message);
  } catch (_) {
    _snack(messenger, callFailedMessage);
  } finally {
    _placing = false;
  }
}

/// DFOI-418: phiên trả phí (call log không có `plan`) đếm ngược từng cuộc gọi từ lúc kết nối, về 0 thì gác máy.
// ponytail: the paid limit is client-side only; a server-side cap for paid sessions would need BE/DB work.
const paidCallLimit = Duration(minutes: 5);

/// Màn đang gọi. Rời màn vì bất kỳ lý do gì (gác máy, hết giờ, lỗi, bị gỡ) đều gọi `/end`.
class CallScreen extends StatefulWidget {
  final CallLaunch launch;
  final CallStyle style;
  final CallBackend? backend;
  final CallEngine? engine;
  final Duration ringTimeout;

  /// DFOI-377: đọc quỹ thời gian (phiên dùng lượt) và gia hạn. Mặc định: ConsultationApi khi không có backend giả.
  final Future<CallLog> Function()? planLog;
  final Future<CallLog> Function()? extendPlan;

  /// Nút riêng của từng phía, đứng trước nút gác máy (dược sĩ: ghi chú, hồ sơ bệnh nhân).
  final List<Widget> Function(BuildContext context)? extraControls;

  /// Đồng hồ của màn (test). Mặc định DateTime.now.
  final DateTime Function()? now;
  const CallScreen({
    super.key,
    required this.launch,
    this.style = CallStyle.material,
    this.backend,
    this.engine,
    this.ringTimeout = const Duration(seconds: 45),
    this.extraControls,
    this.planLog,
    this.extendPlan,
    this.now,
  });

  @override
  State<CallScreen> createState() => _CallScreenState();
}

class _CallScreenState extends State<CallScreen> {
  late final CallController _call = CallController(
    launch: widget.launch,
    backend: widget.backend ?? ConsultationApi(),
    engine: widget.engine ?? ZegoCallEngine(),
    ringTimeout: widget.ringTimeout,
  )..addListener(_changed);
  Timer? _clock;
  bool _closing = false;

  late final Future<CallLog> Function()? _planLog = widget.planLog ??
      (widget.backend == null ? () => ConsultationApi().callLog(widget.launch.info.sessionId) : null);
  late final Future<CallLog> Function()? _extend = widget.extendPlan ??
      (widget.backend == null ? () => ConsultationApi().extendPlanCall(widget.launch.info.sessionId) : null);
  PlanAllowance? _plan;
  DateTime? _planAt;
  bool _planLoading = false, _extending = false;

  /// Lần đọc call log gần nhất (bắt đầu, kể cả lần lỗi): nhịp đọc lại 15 s tính từ đây.
  DateTime? _readAt;

  /// Một lần đọc call log đã thành công và không có `plan`: phiên trả phí.
  bool _paidConfirmed = false;

  bool _zeroHandled = false;

  DateTime _now() => (widget.now ?? DateTime.now)();

  /// Chắc chắn là phiên trả phí: call log nói không có quỹ, hoặc không có call log (backend giả).
  bool get _knownPaid => _paidConfirmed || _planLog == null;

  /// DFOI-418: giây còn lại. Quỹ của máy chủ (phiên dùng lượt) luôn thắng; chắc chắn là phiên trả phí thì
  /// [paidCallLimit] tính từ lúc kết nối. Null trước khi kết nối, hoặc khi chưa đọc được call log
  /// (đang đọc / lỗi) — không bao giờ gác máy theo phỏng đoán.
  int? _remaining() {
    final plan = _plan, at = _planAt, connected = _call.connectedAt;
    if (plan != null && at != null) return planRemainingSeconds(plan, at, _now());
    if (connected == null || !_knownPaid) return null;
    final left = paidCallLimit.inSeconds - _now().difference(connected).inSeconds;
    return left < 0 ? 0 : left;
  }

  /// Hết giờ theo đồng hồ: đọc lại máy chủ một lần (có thể vừa gia hạn); vẫn 0 thì gác máy như nút gác máy.
  /// Phiên trả phí không gia hạn được nên không đọc lại.
  Future<void> _onTimeUp() async {
    if (!_knownPaid) await _readPlan();
    if (!mounted) return;
    if (_remaining() == 0) {
      _call.hangUp();
    } else {
      _zeroHandled = false;
    }
  }

  Future<void> _readPlan() async {
    final load = _planLog;
    if (load == null || _planLoading) return;
    _planLoading = true;
    _readAt = _now();
    try {
      final log = await load();
      if (!mounted) return;
      setState(() {
        _plan = log.plan;
        _planAt = _now();
        if (log.plan == null) _paidConfirmed = true;
      });
    } catch (_) {
    } finally {
      _planLoading = false;
    }
  }

  Future<void> _extendPlan() async {
    final extend = _extend;
    if (extend == null || _extending) return;
    setState(() => _extending = true);
    try {
      final log = await extend();
      if (!mounted) return;
      setState(() {
        _plan = log.plan;
        _planAt = _now();
      });
    } on ConsultationException catch (e) {
      _snack(ScaffoldMessenger.maybeOf(context), e.message);
    } catch (_) {
      _snack(ScaffoldMessenger.maybeOf(context), 'Chưa gia hạn được. Vui lòng thử lại.');
    } finally {
      if (mounted) setState(() => _extending = false);
    }
  }

  @override
  void initState() {
    super.initState();
    _call.start();
  }

  void _changed() {
    if (!mounted) return;
    if (_call.phase == CallPhase.connected && _clock == null) {
      unawaited(_readPlan());
      _clock = Timer.periodic(const Duration(seconds: 1), (_) {
        // Đọc lại 15 s sau lần đọc gần nhất (kể cả lần lỗi). Phiên trả phí không bao giờ có quỹ: thôi đọc.
        final readAt = _readAt;
        if (!_knownPaid && readAt != null && _now().difference(readAt) >= const Duration(seconds: 15)) {
          unawaited(_readPlan());
        }
        if (!_zeroHandled && _remaining() == 0) {
          _zeroHandled = true;
          unawaited(_onTimeUp());
        }
        setState(() {});
      });
    }
    if (_call.ended && !_closing) {
      _closing = true;
      _clock?.cancel();
      final message = _call.endMessage;
      if (message != null) _snack(ScaffoldMessenger.maybeOf(context), message);
      _closeRoute(context);
      return;
    }
    setState(() {});
  }

  @override
  void dispose() {
    _clock?.cancel();
    _call.removeListener(_changed);
    _call.dispose(); // còn mở thì /end + rời phòng
    super.dispose();
  }

  String _status() {
    switch (_call.phase) {
      case CallPhase.connecting:
        return 'Đang kết nối…';
      case CallPhase.ringing:
        return widget.launch.outgoing ? 'Đang gọi…' : 'Đang kết nối…';
      case CallPhase.connected:
        // DFOI-418: the countdown is the only timer (plan allowance, or paidCallLimit from connection).
        final left = _remaining();
        return left == null ? 'Đã kết nối' : 'Còn ${formatCallDuration(left)}';
      case CallPhase.ended:
        return 'Đã kết thúc';
    }
  }

  @override
  Widget build(BuildContext context) {
    final st = widget.style;
    final remote = _call.video ? _call.engine.remoteView : null;
    final local = _call.video && _call.cameraOn ? _call.engine.localView : null;
    return PopScope(
      canPop: false, // chỉ nút gác máy mới rời cuộc gọi
      child: Scaffold(
        backgroundColor: st.background,
        body: Stack(children: [
          if (remote != null) Positioned.fill(child: remote),
          SafeArea(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  ExcludeSemantics(
                    child: Avatar(
                      '',
                      size: 38,
                      fill: st.panel,
                      text: st.text,
                      border: st.panel,
                      url: widget.launch.peerAvatarUrl,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(widget.launch.peerName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: st.text, fontSize: 20, fontWeight: FontWeight.w600)),
                      const SizedBox(height: 4),
                      Text(_status(),
                          key: const ValueKey('call-status'),
                          style: TextStyle(
                              color: _call.phase == CallPhase.connected ? st.text : st.muted,
                              fontSize: 14,
                              fontFeatures: const [FontFeature.tabularFigures()])),
                    ]),
                  ),
                  if (local != null)
                    Container(
                      width: 104,
                      height: 150,
                      decoration: BoxDecoration(border: Border.all(color: st.muted)),
                      child: local,
                    ),
                ]),
              ),
              if (_call.weakNetwork)
                Container(
                  key: const ValueKey('call-weak-network'),
                  margin: const EdgeInsets.fromLTRB(20, 12, 20, 0),
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                  color: const Color(0xCC5A3A00),
                  child: Text(weakNetworkMessage, style: TextStyle(color: st.text, fontSize: 13)),
                ),
              if (_call.phase == CallPhase.connected)
                Builder(builder: (context) {
                  final left = _remaining();
                  final warning = left == null ? null : planWarning(left);
                  if (warning == null) return const SizedBox.shrink();
                  return Container(
                    key: const ValueKey('call-plan-warning'),
                    margin: const EdgeInsets.fromLTRB(20, 12, 20, 0),
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                    color: const Color(0xCC5A3A00),
                    child: Row(children: [
                      Expanded(child: Text(warning, style: TextStyle(color: st.text, fontSize: 13))),
                      if (_plan?.canExtend == true)
                        TextButton(
                          key: const ValueKey('call-plan-extend'),
                          onPressed: _extending ? null : _extendPlan,
                          child: Text(_extending ? 'Đang gia hạn…' : 'Gia hạn', style: TextStyle(color: st.text)),
                        ),
                    ]),
                  );
                }),
              const Spacer(),
              if (remote == null)
                Center(child: st.icon(_call.video ? CallIcon.video : CallIcon.phone, st.muted, 56)),
              const Spacer(),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
                child: Wrap(
                  alignment: WrapAlignment.center,
                  spacing: 14,
                  runSpacing: 12,
                  children: [
                    _button(_call.micOn ? CallIcon.mic : CallIcon.micOff, 'Micro', _call.toggleMic,
                        key: 'call-mic'),
                    _button(_call.speakerOn ? CallIcon.speaker : CallIcon.speakerOff,
                        _call.speakerOn ? 'Tắt loa ngoài' : 'Bật loa ngoài', _call.toggleSpeaker,
                        key: 'call-speaker'),
                    if (_call.video) ...[
                      _button(_call.cameraOn ? CallIcon.camera : CallIcon.cameraOff, 'Camera', _call.toggleCamera,
                          key: 'call-camera'),
                      _button(CallIcon.voiceOnly, 'Chỉ thoại', _call.switchToVoice, key: 'call-voice-only'),
                    ],
                    ...?widget.extraControls?.call(context),
                    _button(CallIcon.hangUp, 'Gác máy', _call.hangUp, key: 'call-hang-up', fill: st.danger),
                  ],
                ),
              ),
            ]),
          ),
        ]),
      ),
    );
  }

  Widget _button(CallIcon icon, String tooltip, VoidCallback onTap, {required String key, Color? fill}) =>
      callControl(widget.style, icon, tooltip, onTap, key: ValueKey(key), fill: fill);
}

/// Nút tròn của màn cuộc gọi; P22 dùng lại cho các nút riêng của dược sĩ.
Widget callControl(CallStyle st, CallIcon icon, String tooltip, VoidCallback? onTap,
        {Key? key, Color? fill, Widget? child}) =>
    Tooltip(
      message: tooltip,
      child: GestureDetector(
        key: key,
        onTap: onTap,
        child: Container(
          width: 56,
          height: 56,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: fill ?? st.panel,
            shape: BoxShape.circle,
            border: fill == null ? Border.all(color: st.muted) : null,
          ),
          child: child ?? st.icon(icon, st.text, 24),
        ),
      ),
    );

/// Màn có cuộc gọi đến (AC1): tên người gọi, thoại/video, Nghe / Từ chối.
class IncomingCallScreen extends StatefulWidget {
  final IncomingCall call;
  final CallStyle style;
  final CallBackend? backend;
  final Future<bool> Function(bool video)? permissions;

  /// Thay màn này bằng màn đang gọi (bệnh nhân: MaterialPageRoute, dược sĩ: 'p22').
  final void Function(BuildContext context, CallLaunch launch) openCall;

  /// Người gọi bỏ cuộc sau 45 giây; mất push CALL_ENDED thì màn này cũng không treo mãi.
  final Duration timeout;
  const IncomingCallScreen({
    super.key,
    required this.call,
    required this.openCall,
    this.style = CallStyle.material,
    this.backend,
    this.permissions,
    this.timeout = const Duration(seconds: 50),
  });

  @override
  State<IncomingCallScreen> createState() => _IncomingCallScreenState();
}

class _IncomingCallScreenState extends State<IncomingCallScreen> {
  late final CallBackend _backend = widget.backend ?? ConsultationApi();
  late final Timer _timeout;
  bool _busy = false, _done = false;

  @override
  void initState() {
    super.initState();
    CallRegistry.register(widget.call.callId, _remoteEnded);
    _timeout = Timer(widget.timeout, () => _leave(null));
    // Màn này tự reo: gỡ thông báo đang reo của cùng cuộc gọi (mở từ thông báo / full-screen), không reo hai lần.
    unawaited(cancelCallNotification(widget.call.callId));
    unawaited(CallTones.ringtone());
  }

  void _remoteEnded([String message = callOverMessage]) => _leave(message);

  /// Từ chối, hết giờ, bên kia gác máy, lỗi: `/end` một lần rồi đóng.
  void _leave(String? message, {bool close = true}) {
    if (_done) return;
    _done = true;
    _timeout.cancel();
    unawaited(CallTones.stop());
    CallRegistry.unregister(widget.call.callId, _remoteEnded);
    unawaited(_backend.endCall(widget.call.callId).catchError((_) {}));
    if (!close || !mounted) return;
    if (message != null) _snack(ScaffoldMessenger.maybeOf(context), message);
    _closeRoute(context);
  }

  bool _handedOff = false;

  Future<void> _accept() async {
    if (_busy || _done) return;
    setState(() => _busy = true);
    unawaited(CallTones.stop()); // đã bấm nghe: chuông không được đè lên tiếng cuộc gọi
    final ok = await (widget.permissions ?? requestCallPermissions)(widget.call.video);
    if (!mounted || _done) return;
    if (!ok) return _leave(callPermissionMessage);
    try {
      final info = await _backend.joinCall(widget.call.callId);
      if (!mounted || _done) return;
      _done = true;
      _timeout.cancel();
      // Giữ đăng ký tới khi màn gọi mở xong (dispose bên dưới): màn gọi chỉ đăng ký ở khung hình sau,
      // gỡ sớm thì placeCall chen vào thấy busy == false.
      _handedOff = true;
      widget.openCall(context, CallLaunch(info, widget.call.callerName, outgoing: false));
    } on ConsultationException catch (e) {
      _leave(e.status == 409 ? e.message : callFailedMessage);
    } catch (_) {
      _leave(callFailedMessage);
    }
  }

  @override
  void dispose() {
    // Bị gỡ khỏi navigator khi chưa nghe máy (đăng xuất, đổi chế độ): coi như từ chối.
    _leave(null, close: false);
    if (_handedOff) CallRegistry.unregister(widget.call.callId, _remoteEnded);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final st = widget.style;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _leave(null); // back hệ thống = từ chối
      },
      child: Scaffold(
        backgroundColor: st.background,
        body: SafeArea(
          child: Column(children: [
            const Spacer(),
            st.icon(widget.call.video ? CallIcon.video : CallIcon.phone, st.muted, 48),
            const SizedBox(height: 18),
            Text(widget.call.callerName,
                textAlign: TextAlign.center,
                style: TextStyle(color: st.text, fontSize: 24, fontWeight: FontWeight.w600)),
            const SizedBox(height: 6),
            Text(widget.call.video ? 'Cuộc gọi video đến' : 'Cuộc gọi thoại đến',
                style: TextStyle(color: st.muted, fontSize: 15)),
            const Spacer(),
            Padding(
              padding: const EdgeInsets.fromLTRB(40, 0, 40, 36),
              child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                Column(children: [
                  callControl(st, CallIcon.hangUp, 'Từ chối', _busy ? null : () => _leave(null),
                      key: const ValueKey('call-decline'), fill: st.danger),
                  const SizedBox(height: 8),
                  Text('Từ chối', style: TextStyle(color: st.text)),
                ]),
                Column(children: [
                  callControl(st, CallIcon.accept, 'Nghe', _busy ? null : _accept,
                      key: const ValueKey('call-accept'),
                      fill: st.accept,
                      child: _busy
                          ? SizedBox(
                              width: 22,
                              height: 22,
                              child: CircularProgressIndicator(strokeWidth: 2, color: st.text),
                            )
                          : null),
                  const SizedBox(height: 8),
                  Text('Nghe', style: TextStyle(color: st.text)),
                ]),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}
