// DFOI-376 · Màn chờ của ghép nhanh. Gửi yêu cầu, chờ không giới hạn (112: yêu cầu sống chừng nào app còn hỏi),
// đếm lên thời gian đã chờ, hỏi lại trạng thái mỗi 3 giây. Có dược sĩ nhận: đóng màn và trả sessionId (hub mở phiên
// tư vấn). Bấm back: yêu cầu vẫn chờ, hub hỏi tiếp ở nền ([PlanCallWaitingView.onBackground]); chỉ "Huỷ yêu cầu"
// mới huỷ. Chờ 1 phút chưa ai nhận: mũi tên chỉ vào nút "đặt ngay" ở góc dưới phải (huỷ rồi mở màn đặt lịch).
// Huỷ / hết hạn / bị đóng không trừ lượt — lượt chỉ trừ khi có người nhận.
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';

import '../../features/consultation/consultation_names.dart';
import '../../features/consultation/plan_call_api.dart';
import '../../features/consultation/plan_call_cooldown.dart';
import '../../prototype/design.dart';

const planCallWaitingRoute = 'plan-call-waiting';

/// Khi yêu cầu đã kết thúc hoặc được huỷ, hub mở màn đặt lịch.
const planWaitBookInstead = '__plan_wait_book__';
const planWaitBookAfterSearch = '__plan_wait_book_after_search__';

/// Khi hết dược sĩ miễn phí và có dược sĩ có phí, hub hiện báo giá trước khi gửi.
const planWaitPaidRequote = '__plan_wait_paid_requote__';
const planWaitRequote = '__plan_wait_requote__';

/// Sau bao lâu chưa ai nhận thì hiện mũi tên chỉ vào nút "đặt ngay".
const planWaitHintAfter = Duration(minutes: 1);

class PlanCallWaitingView extends StatefulWidget {
  final PlanCallApi api;
  final Duration pollEvery;

  /// 106: gửi thẳng một dược sĩ (thẻ dược sĩ ở S31); null = ghép nhanh.
  final String? pharmacistId;

  /// Tên dược sĩ được chọn (yêu cầu gửi thẳng). Có tên và không phải "Tư vấn ngay" thì màn nói "Đang gọi DS. …".
  final String? pharmacistName;

  /// (110) Chủ đề, ghi chú, tệp từ bảng yêu cầu; "Thử lại" gửi lại đúng những thứ này.
  final PlanRequestNote? note;

  /// Mở lại yêu cầu đang chờ ở nền (không gửi yêu cầu mới).
  final String? resumeRequestId;

  /// (130) Yêu cầu đã trả phí (tìm nhanh của người hết lượt). Máy chủ cũng báo qua [PlanCallRequest.paid] — mở lại
  /// từ nền vẫn đúng. Trả phí thì không "Thử lại" (sẽ là yêu cầu dùng lượt) và nói về hoàn tiền thay vì lượt.
  final bool paid;
  /// (DFOI-454) Tạo yêu cầu theo báo giá của một dược sĩ; null thì [api.create].
  final Future<PlanCallRequest> Function()? createRequest;

  /// Tư vấn miễn phí, không lượt. Không có [createRequest] (135, DFOI-445): gửi chung, không chọn dược sĩ — không ai
  /// nhận được thì gợi ý đặt lịch / trả phí. Có [createRequest] (DFOI-454): dược sĩ 0₫ đã chọn.
  final bool free;

  /// Máy chủ cho mỗi dược sĩ 30 giây.
  final bool quick;
  final bool autoVoice;
  final Future<bool> Function(String requestId)? hasPaidFallback;
  final ValueChanged<String>? onPaidFallback;

  /// Bấm back khi đang chờ: yêu cầu vẫn chờ, hub nhận id để hỏi tiếp ở nền.
  final void Function(String requestId)? onBackground;

  /// Chống bấm liên tục (30 giây sau khi huỷ) theo tài khoản đang đăng nhập.
  final String? account;
  final PlanCallCooldown? cooldown;
  const PlanCallWaitingView({
    super.key,
    required this.api,
    this.pollEvery = const Duration(seconds: 3),
    this.pharmacistId,
    this.pharmacistName,
    this.note,
    this.resumeRequestId,
    this.paid = false,
    this.createRequest,
    this.free = false,
    this.quick = false,
    this.autoVoice = false,
    this.hasPaidFallback,
    this.onPaidFallback,
    this.onBackground,
    this.account,
    this.cooldown,
  });
  @override
  State<PlanCallWaitingView> createState() => _WaitingState();
}

enum _Phase { sending, waiting, checkingPaid, noPharmacist, closed, failed }

class _WaitingState extends State<PlanCallWaitingView> {
  _Phase _phase = _Phase.sending;
  PlanCallRequest? _request;
  int _waited = 0;
  String? _error;
  bool _cancelling = false, _polling = false, _done = false, _canRetry = true;
  bool _noFree = false;
  Timer? _tick, _poll, _cooldownTick;
  StreamSubscription<({String id, bool accepted})>? _pushes;
  PlanCallCooldown get _cooldown => widget.cooldown ?? planCallCooldown;
  bool get _paid => widget.paid || (_request?.paid ?? false);
  bool get _free => widget.free || (_request?.free ?? false);
  bool get _quick => widget.quick || (_request?.quick ?? false);
  bool get _voice => widget.autoVoice || (_request?.autoVoice ?? false);
  String? get _named {
    final n = widget.pharmacistName?.trim();
    return !_quick && widget.pharmacistId != null && n != null && n.isNotEmpty ? pharmacistTitle(n) : null;
  }
  int get _handoffs => _request?.handoffs ?? 0;
  static const _refund = 'Tiền sẽ được hoàn tự động về phương thức thanh toán ban đầu.';
  int get _wait => _cooldown.remaining(widget.account);

  @override
  void initState() {
    super.initState();
    _pushes = planCallPushEvents.listen((event) {
      if (event.accepted && event.id == _request?.id) unawaited(_check());
    });
    final resume = widget.resumeRequestId;
    if (resume != null) {
      _request = PlanCallRequest(id: resume, status: PlanCallStatus.open);
      _phase = _Phase.waiting;
      _startTimers();
      _check();
    } else {
      _send();
    }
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
      _noFree = false;
    });
    try {
      final r = await (widget.createRequest?.call() ?? widget.api.create(
        pharmacistId: widget.pharmacistId,
        note: widget.note,
        free: widget.free,
      ));
      if (!mounted) return;
      _apply(r);
      if (_phase == _Phase.waiting) _startTimers();
    } on PlanCallFailure catch (e) {
      if (e.status == 429) _cooldown.start(widget.account);
      if (mounted) {
        setState(() {
          _phase = _Phase.failed;
          _error = e.message;
          _canRetry =
              !(e.status == 409 &&
                  (e.error == 'pharmacist not on duty' ||
                      e.error == 'you already have an active session'));
          _noFree = e.status == 409 && e.error == 'no free pharmacist';
          if (_noFree) _canRetry = false;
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
      setState(() => _waited++);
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
      // Mất mạng một lúc: lần hỏi sau thử lại.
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
          // Đồng hồ máy chủ thắng khi nó đi trước (mở lại từ nền, máy ngủ một lúc).
          if (r.waitedSeconds > _waited) _waited = r.waitedSeconds;
        });
      case PlanCallStatus.accepted:
        _finish(r.sessionId);
      case PlanCallStatus.expired:
        _stopTimers();
        final checkPaid = widget.hasPaidFallback;
        final canTryPaid = r.canTryPaidFallback ?? (_quick && _free && !_paid);
        if (canTryPaid && r.closeReason == 'NO_PHARMACIST' && checkPaid != null) {
          setState(() => _phase = _Phase.checkingPaid);
          unawaited(_checkPaidFallback(r.id, checkPaid));
          return;
        }
        setState(() => _phase = _Phase.noPharmacist);
      case PlanCallStatus.cancelled:
        _stopTimers();
        setState(() => _phase = _Phase.closed);
    }
  }

  Future<void> _checkPaidFallback(String requestId, Future<bool> Function(String) check) async {
    try {
      final available = await check(requestId);
      if (!mounted || _done) return;
      if (available) {
        widget.onPaidFallback?.call(requestId);
        _finish(planWaitPaidRequote);
      } else {
        setState(() => _phase = _Phase.noPharmacist);
      }
    } catch (_) {
      if (!mounted || _done) return;
      setState(() => _phase = _Phase.failed);
    }
  }

  void _finish(String? sessionId) {
    if (_done) return;
    _done = true;
    _stopTimers();
    if (mounted) Navigator.of(context).pop(sessionId);
  }

  /// Back khi đang chờ: không huỷ, hub hỏi tiếp ở nền.
  void _leave() {
    final r = _request;
    if (r != null && _phase == _Phase.waiting) widget.onBackground?.call(r.id);
    _finish(null);
  }

  /// Huỷ yêu cầu. [then]: kết quả pop khi đã huỷ (null = về hub, [planWaitBookInstead] = mở đặt lịch).
  Future<void> _cancel({String? then}) async {
    final r = _request;
    if (r == null || _phase != _Phase.waiting) {
      _finish(then);
      return;
    }
    setState(() => _cancelling = true);
    try {
      final after = await widget.api.cancel(r.id);
      // Đồng hồ 30 giây bắt đầu khi huỷ thật (Huy, 12/11) — không phải khi gửi.
      if (after.status == PlanCallStatus.cancelled) {
        _cooldown.start(widget.account);
      }
      if (!mounted) return;
      // Có dược sĩ vừa nhận đúng lúc bấm huỷ: vào phiên thay vì bỏ.
      _finish(after.status == PlanCallStatus.accepted ? after.sessionId : then);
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
    _pushes?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: _phase != _Phase.waiting,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop) _leave();
    },
    child: Stack(
      children: [
        Screen(
          masthead: Masthead(
            kicker: '',
            title: _named == null ? 'Tìm dược sĩ' : _voice ? 'Gọi dược sĩ' : 'Nhắn dược sĩ',
            back: true,
            onBack: _leave,
          ),
          body: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ..._body(),
              if (_error != null && _phase != _Phase.failed) ...[
                const SizedBox(height: 12),
                Text(_error!, style: serif(14, color: T.red)),
              ],
              // Chừa chỗ cho nút "đặt ngay" ở góc dưới phải.
              if (_phase == _Phase.waiting) const SizedBox(height: 150),
            ],
          ),
        ),
        if (_phase == _Phase.waiting)
          Positioned(
            left: 16,
            right: 16,
            bottom: 12 + MediaQuery.paddingOf(context).bottom,
            child: _BookInstead(
              hint: _waited >= planWaitHintAfter.inSeconds,
              onTap: _cancelling
                  ? null
                  : () => _cancel(then: planWaitBookInstead),
            ),
          ),
      ],
    ),
  );

  List<Widget> _body() => switch (_phase) {
    _Phase.sending || _Phase.checkingPaid => [
      const SizedBox(height: 40),
      const Center(child: CircularProgressIndicator(color: T.green)),
      const SizedBox(height: 16),
      Center(
        child: Text(
          _phase == _Phase.checkingPaid ? 'Đang tìm dược sĩ có phí…' : 'Đang gửi yêu cầu…',
          style: serif(16, color: T.n700),
        ),
      ),
    ],
    _Phase.waiting => [
      const SizedBox(height: 16),
      Center(child: PlanWaitingRings(seconds: _waited)),
      const SizedBox(height: 22),
      Text(
        _named == null
            ? 'Đang tìm dược sĩ rảnh'
            : _voice
            ? 'Đang gọi $_named'
            : 'Đang chờ $_named nhận tin nhắn',
        key: const ValueKey('plan-wait-headline'),
        textAlign: TextAlign.center,
        style: serif(23, weight: FontWeight.w600),
      ),
      const SizedBox(height: 12),
      Text(
        _quick
            ? 'Đã gửi tới dược sĩ phù hợp nhất đang trực. Nếu dược sĩ bận, sau 30 giây yêu cầu tự chuyển sang '
                  'người kế tiếp — bạn không cần làm gì.'
            : _named != null
            ? (_voice
                  ? 'Yêu cầu gọi đã gửi tới $_named. Dược sĩ nhận là cuộc gọi bắt đầu.'
                  : 'Yêu cầu nhắn tin đã gửi tới $_named. Dược sĩ nhận là hai bên bắt đầu trò chuyện.')
            : widget.pharmacistId != null
            ? 'Đã gửi yêu cầu tới dược sĩ bạn chọn. Dược sĩ nhận là bắt đầu tư vấn.'
            : 'Mọi dược sĩ đang trực đều thấy yêu cầu của bạn. Người nhận đầu tiên sẽ tư vấn cho bạn.',
        textAlign: TextAlign.center,
        style: serif(15, color: T.n700, height: 1.5),
      ),
      if (_quick && _handoffs > 0) ...[
        const SizedBox(height: 10),
        Text(
          _handoffs == 1 ? 'Đã chuyển sang dược sĩ khác.' : 'Đã chuyển sang dược sĩ khác ($_handoffs lần).',
          key: const ValueKey('plan-wait-handoff'),
          textAlign: TextAlign.center,
          style: serif(14, weight: FontWeight.w600, color: T.green),
        ),
      ],
      const Divider(height: 36, color: T.n300),
      Container(
        padding: const EdgeInsets.all(14),
        decoration: const BoxDecoration(
          color: T.greenTint,
          border: Border(left: BorderSide(color: T.green, width: 4)),
        ),
        child: Text(
          _paid
              ? 'Bạn đã thanh toán. Huỷ hoặc không có dược sĩ nhận thì tiền được hoàn tự động. '
                    'Bạn có thể rời màn hình này, yêu cầu vẫn chờ.'
              : _free
              ? 'Phiên này miễn phí và không dùng lượt gọi. Bạn có thể rời màn hình này, yêu cầu vẫn chờ.'
              : widget.autoVoice || (_request?.autoVoice ?? false)
              ? 'Trừ một lượt khi dược sĩ nhận yêu cầu. Huỷ trước khi được nhận không mất lượt.'
              : 'Hệ thống giữ một lượt khi dược sĩ nhận và tính lượt khi bạn bắt đầu cuộc gọi.',
          style: serif(15),
        ),
      ),
      const SizedBox(height: 24),
      SecondaryButton(
        _cancelling ? 'Đang huỷ…' : 'Huỷ yêu cầu',
        key: const ValueKey('plan-wait-cancel'),
        onTap: _cancelling ? null : () => _cancel(),
        border: T.red,
        text: T.red,
      ),
    ],
    _Phase.noPharmacist when _quick => _ended(
      'Hiện chưa tìm được dược sĩ cho bạn',
      'Bạn có muốn đặt lịch tư vấn không?'
          '${_paid ? '\n$_refund' : _free ? '' : '\nBạn chưa bị trừ lượt.'}',
      book: true,
      retry: false,
      searchAgain: true,
    ),
    _Phase.noPharmacist when _paid => _ended('Hiện chưa có dược sĩ rảnh', _refund, retry: false),
    _Phase.closed when _paid => _ended('Đã huỷ yêu cầu', _refund, retry: false),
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
    _Phase.failed when _noFree => _noFreePharmacist(),
    _Phase.failed when _request?.status == PlanCallStatus.expired => _ended(
      'Chưa kiểm tra được dược sĩ có phí',
      'Bạn có thể đặt lịch tư vấn.',
      book: true,
      retry: false,
    ),
    _Phase.failed => _ended(
      'Chưa gửi được yêu cầu',
      _error ?? 'Có lỗi xảy ra. Vui lòng thử lại.',
      retry: _canRetry,
    ),
  };

  List<Widget> _ended(String title, String body, {bool retry = true, bool book = false, bool searchAgain = false}) => [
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
    if (book) ...[
      PrimaryButton(
        'Đặt lịch tư vấn',
        key: const ValueKey('plan-wait-book-ended'),
        onTap: () => _finish(planWaitBookAfterSearch),
      ),
      const SizedBox(height: 10),
    ],
    if (searchAgain) ...[
      SecondaryButton(
        'Tìm lại',
        key: const ValueKey('plan-wait-requote'),
        onTap: () => _finish(planWaitRequote),
      ),
      const SizedBox(height: 10),
    ],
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

  /// DFOI-445 AC5: không ai đang nhận phiên miễn phí — không tạo gì, gợi ý đặt lịch hoặc dược sĩ có phí.
  List<Widget> _noFreePharmacist() => [
    const SizedBox(height: 32),
    Text(
      'Hiện chưa có dược sĩ nhận tư vấn miễn phí',
      key: const ValueKey('plan-wait-ended'),
      textAlign: TextAlign.center,
      style: serif(22, weight: FontWeight.w600),
    ),
    const SizedBox(height: 8),
    Text(
      'Bạn có thể đặt lịch với một dược sĩ, hoặc chọn dược sĩ có phí trong danh sách.',
      textAlign: TextAlign.center,
      style: serif(14, color: T.n700, height: 1.5),
    ),
    const SizedBox(height: 28),
    PrimaryButton(
      'Đặt lịch',
      key: const ValueKey('plan-wait-free-book'),
      color: T.green,
      onTap: () => _finish(planWaitBookInstead),
    ),
    const SizedBox(height: 10),
    SecondaryButton(
      'Xem dược sĩ có phí',
      key: const ValueKey('plan-wait-free-paid'),
      onTap: () => _finish(null),
    ),
  ];
}

/// Vòng xanh của màn chờ (thiết kế màn chờ yêu cầu nhắn tin cũ, DFOI-298): ba vòng nhạt dần, giữa là đồng hồ mm:ss.
/// Đập như nhịp tim — hai nhịp "thình thịch" rồi nghỉ, mỗi nhịp một vòng sóng lan ra rồi tan, như chuông đang đổ.
/// Máy bật "giảm chuyển động" thì đứng yên.
class PlanWaitingRings extends StatefulWidget {
  final int seconds;
  const PlanWaitingRings({super.key, required this.seconds});

  @override
  State<PlanWaitingRings> createState() => _PlanWaitingRingsState();
}

class _PlanWaitingRingsState extends State<PlanWaitingRings>
    with SingleTickerProviderStateMixin {
  // Một chu kỳ = nhịp 1 (0–0.14), nhịp 2 (0.22–0.36), nghỉ tới hết.
  late final AnimationController _beat = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1500),
  );

  int _cycle = 0;
  double _lastT = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _beat.stop();
      _beat.value = 0;
    } else if (!_beat.isAnimating) {
      _beat.repeat();
    }
  }

  @override
  void dispose() {
    _beat.dispose();
    super.dispose();
  }

  /// Độ "phồng" của một nhịp bắt đầu ở [start], dài [length]: lên nhanh, xuống chậm.
  static double _thump(double t, double start, double length) {
    final x = (t - start) / length;
    if (x <= 0 || x >= 1) return 0;
    return x < 0.3
        ? Curves.easeOut.transform(x / 0.3)
        : 1 - Curves.easeIn.transform((x - 0.3) / 0.7);
  }

  /// Sóng của một nhịp: lan từ vòng giữa ra ngoài trong [length], mờ dần.
  Widget _wave(double t, double start, double length) {
    final x = ((t - start) / length);
    if (x <= 0 || x >= 1) return const SizedBox.shrink();
    final e = Curves.easeOut.transform(x);
    final size = 94 + (230 - 94) * e;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(
          color: T.green.withValues(alpha: (1 - x) * 0.55),
          width: 2.5 * (1 - x) + 0.5,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final seconds = widget.seconds;
    final mm = (seconds ~/ 60).toString().padLeft(2, '0');
    final ss = (seconds % 60).toString().padLeft(2, '0');
    return Semantics(
      label: 'Đã chờ ${seconds ~/ 60} phút ${seconds % 60} giây',
      child: SizedBox(
        width: 230,
        height: 230,
        child: AnimatedBuilder(
          animation: _beat,
          builder: (context, _) {
            final t = _beat.value;
            // Mỗi vòng lặp một bộ hạt mới (hướng bay khác nhau).
            if (t < _lastT) _cycle++;
            _lastT = t;
            final pulse = _thump(t, 0, 0.14) + 0.75 * _thump(t, 0.22, 0.14);
            return Stack(
              alignment: Alignment.center,
              children: [
                _wave(t, 0, 0.7),
                _wave(t, 0.22, 0.7),
                // Hạt bắn ra từ vòng giữa ở mỗi nhịp.
                Positioned.fill(
                  child: IgnorePointer(
                    child: CustomPaint(painter: _BeatParticles(t, _cycle)),
                  ),
                ),
                // Không còn vòng mảnh sát vòng giữa: sóng nhịp tim lan ra trông rõ hơn.
                for (final (i, (size, color)) in [
                  (210.0, T.greenMid3),
                  (156.0, T.greenMid2),
                ].indexed)
                  Transform.scale(
                    // Vòng trong rung mạnh hơn vòng ngoài.
                    scale: 1 + pulse * (0.05 - i * 0.012),
                    child: Container(
                      width: size,
                      height: size,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: color,
                          width: 1 + pulse * 0.8,
                        ),
                      ),
                    ),
                  ),
                Transform.scale(
                  scale: 1 + pulse * 0.09,
                  child: Container(
                    width: 94,
                    height: 94,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: T.green,
                      boxShadow: [
                        BoxShadow(
                          color: T.green.withValues(alpha: 0.35 * pulse),
                          blurRadius: 18 * pulse,
                          spreadRadius: 4 * pulse,
                        ),
                      ],
                    ),
                    child: Text(
                      '$mm:$ss',
                      key: const ValueKey('plan-wait-countdown'),
                      style: serif(
                        25,
                        weight: FontWeight.w600,
                        color: T.ground,
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// Hạt của mỗi nhịp tim: ~16 chấm xanh bắn ra từ vòng giữa theo các hướng ngẫu nhiên (cố định theo [cycle]),
/// bay chậm dần và mờ đi. Nhịp 1 lúc t = 0, nhịp 2 lúc t = 0.22 (cùng nhịp với [PlanWaitingRings]).
class _BeatParticles extends CustomPainter {
  final double t;
  final int cycle;
  const _BeatParticles(this.t, this.cycle);

  static const _beats = [(0.0, 16, 1.0), (0.22, 12, 0.75)];
  static const _life = 0.72;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final paint = Paint();
    for (final (b, (start, count, strength)) in _beats.indexed) {
      final x = (t - start) / _life;
      if (x <= 0 || x >= 1) continue;
      final rng = math.Random(cycle * 7 + b);
      final travel = Curves.easeOutCubic.transform(x);
      for (var i = 0; i < count; i++) {
        final angle = i * 2 * math.pi / count + rng.nextDouble() * 0.6;
        final speed = 0.55 + rng.nextDouble() * 0.6;
        final dist = 50 + 72 * speed * strength * travel;
        final radius = (1.4 + rng.nextDouble() * 2.2) * (1 - 0.5 * x);
        final color = rng.nextBool() ? T.green : T.greenMid2;
        paint.color = color.withValues(alpha: (1 - x) * 0.85);
        canvas.drawCircle(
          center + Offset(math.cos(angle), math.sin(angle)) * dist,
          radius,
          paint,
        );
      }
    }
  }

  @override
  bool shouldRepaint(_BeatParticles old) => old.t != t || old.cycle != cycle;
}

/// Nút nhỏ góc dưới phải: "Bạn đã chờ quá lâu? Hãy bấm vào đây để đặt ngay". [hint]: mũi tên nhún lên xuống chỉ
/// vào nút (sau [planWaitHintAfter] chưa ai nhận) — không âm thanh, không thông báo.
class _BookInstead extends StatefulWidget {
  final bool hint;
  final VoidCallback? onTap;
  const _BookInstead({required this.hint, required this.onTap});
  @override
  State<_BookInstead> createState() => _BookInsteadState();
}

class _BookInsteadState extends State<_BookInstead>
    with SingleTickerProviderStateMixin {
  late final AnimationController _bounce = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 650),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(_BookInstead oldWidget) {
    super.didUpdateWidget(oldWidget);
    _sync();
  }

  void _sync() {
    if (widget.hint && !MediaQuery.disableAnimationsOf(context)) {
      if (!_bounce.isAnimating) _bounce.repeat(reverse: true);
    } else {
      _bounce.stop();
      _bounce.value = 0;
    }
  }

  @override
  void dispose() {
    _bounce.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.end,
    children: [
      if (widget.hint)
        AnimatedBuilder(
          animation: _bounce,
          builder: (context, child) => Transform.translate(
            offset: Offset(0, -10 * Curves.easeInOut.transform(_bounce.value)),
            child: child,
          ),
          child: const Padding(
            key: ValueKey('plan-wait-hint'),
            padding: EdgeInsets.only(right: 36, bottom: 4),
            child: PhosphorIcon(
              PhosphorIconsDuotone.arrowDown,
              size: 30,
              color: T.green,
            ),
          ),
        ),
      // Nút nằm trên Screen (trong Stack), ngoài Material của Scaffold: cần Material riêng cho hiệu ứng chạm.
      Material(
        type: MaterialType.transparency,
        child: Semantics(
          button: true,
          child: InkWell(
            key: const ValueKey('plan-wait-book'),
            onTap: widget.onTap,
            borderRadius: BorderRadius.circular(2),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
              // Một dòng, chữ xám, không khung; màn hẹp thì thu nhỏ chữ thay vì xuống dòng.
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerRight,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const PhosphorIcon(
                      PhosphorIconsDuotone.calendarBlank,
                      size: 16,
                      color: T.n600,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      'Bạn đã chờ quá lâu? Hãy bấm vào đây để đặt ngay',
                      maxLines: 1,
                      style: serif(13, color: T.n600),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    ],
  );
}
