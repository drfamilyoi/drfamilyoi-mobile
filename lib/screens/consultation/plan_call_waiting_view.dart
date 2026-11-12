// DFOI-376 · Màn chờ của ghép nhanh. Gửi yêu cầu, đếm ngược 3 phút theo giây còn lại của máy chủ, hỏi lại
// trạng thái mỗi 3 giây. Có dược sĩ nhận: đóng màn và trả sessionId (hub mở phiên tư vấn). Hết giờ: "Hiện chưa
// có dược sĩ rảnh". Huỷ / hết giờ / bị đóng không trừ lượt — lượt chỉ trừ khi có người nhận.
import 'dart:async';

import 'package:flutter/material.dart';

import '../../features/consultation/plan_call_api.dart';
import '../../features/consultation/plan_call_cooldown.dart';
import '../../prototype/design.dart';

const planCallWaitingRoute = 'plan-call-waiting';

class PlanCallWaitingView extends StatefulWidget {
  final PlanCallApi api;
  final Duration pollEvery;

  /// 106: gửi thẳng một dược sĩ (thẻ dược sĩ ở S31); null = ghép nhanh.
  final String? pharmacistId;

  /// (110) Chủ đề, ghi chú, tệp từ bảng yêu cầu; "Thử lại" gửi lại đúng những thứ này.
  final PlanRequestNote? note;

  /// Chống bấm liên tục (1 phút sau khi huỷ) theo tài khoản đang đăng nhập.
  final String? account;
  final PlanCallCooldown? cooldown;
  const PlanCallWaitingView({
    super.key,
    required this.api,
    this.pollEvery = const Duration(seconds: 3),
    this.pharmacistId,
    this.note,
    this.account,
    this.cooldown,
  });
  @override
  State<PlanCallWaitingView> createState() => _WaitingState();
}

enum _Phase { sending, waiting, noPharmacist, closed, failed }

class _WaitingState extends State<PlanCallWaitingView> {
  _Phase _phase = _Phase.sending;
  PlanCallRequest? _request;
  int _remaining = 180;
  String? _error;
  bool _cancelling = false, _polling = false, _done = false, _canRetry = true;
  Timer? _tick, _poll, _cooldownTick;
  PlanCallCooldown get _cooldown => widget.cooldown ?? planCallCooldown;
  int get _wait => _cooldown.remaining(widget.account);

  @override
  void initState() {
    super.initState();
    _send();
  }

  Future<void> _send() async {
    if (_wait > 0) {
      // Hub đã khoá nút; phòng trường hợp mở màn đúng lúc đồng hồ còn chạy.
      setState(() {
        _phase = _Phase.failed;
        _error = const PlanCallFailure(429).message;
      });
      _watchCooldown();
      return;
    }
    setState(() {
      _phase = _Phase.sending;
      _error = null;
      _canRetry = true;
    });
    try {
      final r = await widget.api.create(pharmacistId: widget.pharmacistId, note: widget.note);
      if (!mounted) return;
      _apply(r);
      if (_phase == _Phase.waiting) _startTimers();
    } on PlanCallFailure catch (e) {
      if (e.status == 429) _cooldown.start(widget.account);
      if (mounted) {
        setState(() {
          _phase = _Phase.failed;
          _error = e.message;
          _canRetry = !(e.status == 409 && e.error == 'pharmacist not on duty');
        });
        _watchCooldown();
      }
    }
  }

  void _startTimers() {
    _tick?.cancel();
    _poll?.cancel();
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted || _phase != _Phase.waiting) return;
      setState(() => _remaining = (_remaining - 1).clamp(0, 9999));
      if (_remaining == 0) _check();
    });
    _poll = Timer.periodic(widget.pollEvery, (_) => _check());
  }

  void _stopTimers() {
    _tick?.cancel();
    _poll?.cancel();
    _watchCooldown();
  }

  /// Màn kết thúc: vẽ lại mỗi giây cho tới khi "Thử lại" mở.
  void _watchCooldown() {
    _cooldownTick?.cancel();
    if (_wait == 0) return;
    _cooldownTick = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) return t.cancel();
      setState(() {});
      if (_wait == 0) t.cancel();
    });
  }

  Future<void> _check() async {
    final r = _request;
    if (r == null || _polling || _phase != _Phase.waiting) return;
    _polling = true;
    try {
      final next = await widget.api.detail(r.id);
      if (mounted) _apply(next);
    } catch (_) {
      // Mất mạng một lúc: lần hỏi sau thử lại. Hết giờ trên máy mà chưa hỏi được thì vẫn chờ máy chủ.
    } finally {
      _polling = false;
    }
  }

  void _apply(PlanCallRequest r) {
    _request = r;
    switch (r.status) {
      case PlanCallStatus.open:
        setState(() {
          _phase = _Phase.waiting;
          _remaining = r.remainingSeconds;
        });
      case PlanCallStatus.accepted:
        _finish(r.sessionId);
      case PlanCallStatus.expired:
        _stopTimers();
        setState(() => _phase = _Phase.noPharmacist);
      case PlanCallStatus.cancelled:
        _stopTimers();
        setState(() => _phase = _Phase.closed);
    }
  }

  void _finish(String? sessionId) {
    if (_done) return;
    _done = true;
    _stopTimers();
    if (mounted) Navigator.of(context).pop(sessionId);
  }

  Future<void> _cancel() async {
    final r = _request;
    if (r == null || _phase != _Phase.waiting) {
      _finish(null);
      return;
    }
    setState(() => _cancelling = true);
    try {
      final after = await widget.api.cancel(r.id);
      // Đồng hồ 1 phút bắt đầu khi huỷ thật (Huy, 12/11) — không phải khi gửi.
      if (after.status == PlanCallStatus.cancelled) _cooldown.start(widget.account);
      if (!mounted) return;
      // Có dược sĩ vừa nhận đúng lúc bấm huỷ: vào phiên thay vì bỏ.
      _finish(after.status == PlanCallStatus.accepted ? after.sessionId : null);
    } on PlanCallFailure catch (e) {
      if (mounted) {
        setState(() {
          _cancelling = false;
          _error = e.message;
        });
      }
    }
  }

  @override
  void dispose() {
    _tick?.cancel();
    _poll?.cancel();
    _cooldownTick?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: _phase != _Phase.waiting,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop) _cancel();
    },
    child: Screen(
      masthead: Masthead(
        kicker: 'Gọi theo gói',
        title: 'Tìm dược sĩ',
        back: true,
        onBack: _cancel,
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ..._body(),
          if (_error != null && _phase != _Phase.failed) ...[
            const SizedBox(height: 12),
            Text(_error!, style: serif(14, color: T.red)),
          ],
        ],
      ),
    ),
  );

  List<Widget> _body() => switch (_phase) {
    _Phase.sending => [
      const SizedBox(height: 40),
      const Center(child: CircularProgressIndicator(color: T.green)),
      const SizedBox(height: 16),
      Center(
        child: Text('Đang gửi yêu cầu…', style: serif(16, color: T.n700)),
      ),
    ],
    _Phase.waiting => [
      const SizedBox(height: 16),
      Center(child: PlanWaitingRings(seconds: _remaining)),
      const SizedBox(height: 22),
      Text(
        'Đang tìm dược sĩ rảnh',
        textAlign: TextAlign.center,
        style: serif(23, weight: FontWeight.w600),
      ),
      const SizedBox(height: 12),
      Text(
        widget.pharmacistId != null
            ? 'Đã gửi yêu cầu tới dược sĩ bạn chọn. Dược sĩ nhận là bắt đầu tư vấn.'
            : 'Mọi dược sĩ đang trực đều thấy yêu cầu của bạn. Người nhận đầu tiên sẽ tư vấn cho bạn.',
        textAlign: TextAlign.center,
        style: serif(15, color: T.n700, height: 1.5),
      ),
      const Divider(height: 36, color: T.n300),
      Container(
        padding: const EdgeInsets.all(14),
        decoration: const BoxDecoration(
          color: T.greenTint,
          border: Border(left: BorderSide(color: T.green, width: 4)),
        ),
        child: Text(
          'Chỉ trừ lượt khi có dược sĩ nhận. Huỷ hoặc hết giờ không mất lượt.',
          style: serif(15),
        ),
      ),
      const SizedBox(height: 24),
      SecondaryButton(
        _cancelling ? 'Đang huỷ…' : 'Huỷ yêu cầu',
        key: const ValueKey('plan-wait-cancel'),
        onTap: _cancelling ? null : _cancel,
        border: T.red,
        text: T.red,
      ),
    ],
    _Phase.noPharmacist =>
      widget.pharmacistId != null
          ? _ended(
              'Dược sĩ chưa phản hồi',
              'Bạn chưa bị trừ lượt. Hãy thử lại sau ít phút hoặc chọn dược sĩ khác trong danh sách.',
            )
          : _ended(
              'Hiện chưa có dược sĩ rảnh',
              'Bạn chưa bị trừ lượt. Hãy thử lại sau ít phút hoặc chọn dược sĩ trong danh sách.',
            ),
    _Phase.closed => switch (_request?.closeReason) {
      'REJECTED' => _ended(
        'Dược sĩ đã từ chối',
        'Bạn chưa bị trừ lượt. Hãy chọn dược sĩ khác hoặc bấm "Gọi dược sĩ ngay".',
        retry: false,
      ),
      'NO_QUOTA' => _ended(
        'Bạn đã hết lượt gọi',
        'Hãy chọn dược sĩ trong danh sách để tư vấn trả phí.',
        retry: false,
      ),
      _ => _ended(
        'Yêu cầu đã đóng',
        'Bạn chưa bị trừ lượt. Số lượt có thể vừa thay đổi — quay lại để xem.',
      ),
    },
    _Phase.failed => _ended(
      'Chưa gửi được yêu cầu',
      _error ?? 'Có lỗi xảy ra. Vui lòng thử lại.',
      retry: _canRetry,
    ),
  };

  List<Widget> _ended(String title, String body, {bool retry = true}) => [
    const SizedBox(height: 32),
    Text(
      title,
      key: const ValueKey('plan-wait-ended'),
      textAlign: TextAlign.center,
      style: serif(22, weight: FontWeight.w600),
    ),
    const SizedBox(height: 8),
    Text(
      body,
      textAlign: TextAlign.center,
      style: serif(14, color: T.n700, height: 1.5),
    ),
    const SizedBox(height: 28),
    if (retry) ...[
      PrimaryButton(
        _wait > 0 ? 'Thử lại sau ${_wait}s' : 'Thử lại',
        key: const ValueKey('plan-wait-retry'),
        color: _wait > 0 ? T.n300 : T.green,
        onTap: _wait > 0
            ? null
            : () {
                _request = null;
                _send();
              },
      ),
      const SizedBox(height: 10),
    ],
    SecondaryButton(
      'Quay lại',
      key: const ValueKey('plan-wait-back'),
      onTap: () => _finish(null),
    ),
  ];
}

/// Vòng xanh của màn chờ (thiết kế màn chờ yêu cầu nhắn tin cũ, DFOI-298): ba vòng nhạt dần, giữa là đồng hồ mm:ss.
class PlanWaitingRings extends StatelessWidget {
  final int seconds;
  const PlanWaitingRings({super.key, required this.seconds});

  @override
  Widget build(BuildContext context) {
    final mm = (seconds ~/ 60).toString().padLeft(2, '0');
    final ss = (seconds % 60).toString().padLeft(2, '0');
    return Semantics(
      label: 'Còn ${seconds ~/ 60} phút ${seconds % 60} giây',
      child: SizedBox(
        width: 210,
        height: 210,
        child: Stack(
          alignment: Alignment.center,
          children: [
            for (final (size, color) in [
              (210.0, T.greenMid3),
              (156.0, T.greenMid2),
              (106.0, T.greenMid),
            ])
              Container(
                width: size,
                height: size,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(color: color),
                ),
              ),
            Container(
              width: 94,
              height: 94,
              alignment: Alignment.center,
              decoration: const BoxDecoration(shape: BoxShape.circle, color: T.green),
              child: Text(
                '$mm:$ss',
                key: const ValueKey('plan-wait-countdown'),
                style: serif(25, weight: FontWeight.w600, color: T.ground),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
