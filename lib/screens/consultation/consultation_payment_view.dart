// DFOI-308 · Trả trước một phiên tư vấn (BR-new-6). Mở từ bảng gửi yêu cầu của S31 và từ S55; trả về
// [ConsultationPaid] khi BE xác nhận và đã tạo yêu cầu/lịch hẹn, null khi người dùng rời màn hoặc khung giờ
// vừa bị đặt. Trang cổng (WebView trong app, DFOI-330) quay về chưa phải là đã trả: chỉ `GET /payments/{id}` nói PAID.
// DFOI-335: tệp kèm ghi chú đã tải lên ở S31/S55; ở đây chỉ gắn vào thanh toán ngay sau checkout, trước khi
// mở cổng — yêu cầu/lịch hẹn chỉ có khi đã trả, nên dược sĩ không bao giờ thấy ghi chú thiếu tệp.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../features/consultation/booking_api.dart' show bookingError, bookingHour;
import '../../features/consultation/consultation_attachments.dart';
import '../../features/consultation/consultation_checkout_api.dart';
import '../../features/consultation/consultation_models.dart';
import '../../features/consultation/consultation_runtime.dart' show consultationCheckoutApi;
import '../../features/subscription/payment_webview.dart';
import '../../features/subscription/subscription_api.dart' show vnd;
import '../../features/subscription/subscription_screens.dart' show paymentGateways, paymentRadio;
import '../../prototype/design.dart';

class ConsultationPaid {
  /// planRequestId (130): tìm nhanh trả phí — yêu cầu đang chờ mọi dược sĩ đang trực, mở màn chờ với id này.
  final String? sessionId, bookingId, planRequestId;
  final ConsultationFee? freeQuote;
  const ConsultationPaid({this.sessionId, this.bookingId, this.planRequestId, this.freeQuote});
}

class ConsultationPaymentView extends StatefulWidget {
  /// null (130) = tìm nhanh trả phí: chưa có dược sĩ, trả xong mọi dược sĩ đang trực thấy yêu cầu.
  final String? pharmacistId;
  final String pharmacistName, topic;
  final String? note, startsAt, slotLabel;
  final ConsultationFee fee;
  final bool autoVoice;
  /// DFOI-492: "Tư vấn ngay" trả phí — trả xong là một yêu cầu chờ (planRequestId), tự chuyển dược sĩ.
  final bool quick;
  final String? previousQuickSearchId;
  final List<String> attachmentIds;

  /// Chỉ test truyền vào.
  final ConsultationCheckoutApi? api;
  final ConsultationAttachmentStore? store;
  final Future<bool> Function(Uri)? openUrl;
  final Duration poll;
  const ConsultationPaymentView({
    super.key,
    this.pharmacistId,
    required this.pharmacistName,
    required this.fee,
    this.autoVoice = false,
    this.quick = false,
    this.previousQuickSearchId,
    required this.topic,
    this.note,
    this.startsAt,
    this.slotLabel,
    this.attachmentIds = const [],
    this.api,
    this.store,
    this.openUrl,
    this.poll = const Duration(seconds: 3),
  });
  @override
  State<ConsultationPaymentView> createState() => _PaymentState();
}

enum _Stage { choose, opening, waiting, refunded, failed }

class _PaymentState extends State<ConsultationPaymentView> with WidgetsBindingObserver {
  late final _api = widget.api ?? consultationCheckoutApi;
  late final _store = widget.store ?? consultationAttachments;
  String _gateway = 'VNPAY';
  _Stage _stage = _Stage.choose;
  String? _error, _refundReason;
  bool _slotTaken = false, _checking = false, _closed = false, _cancelling = false;
  ConsultationCheckout? _checkout;
  late ConsultationFee _fee = widget.fee;
  String _attempt = newAttachmentId();
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    _timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// Mọi đường đóng màn đi qua đây: dừng hỏi, và chỉ pop một lần.
  void _leave([Object? result]) {
    if (_closed) return;
    _closed = true;
    _timer?.cancel();
    closePaymentPage(context); // nhịp PAID tới khi trang cổng còn mở: không pop nhầm trang đó với kết quả
    Navigator.of(context).pop(result);
  }

  /// Quay lại từ app ví/ngân hàng: hỏi ngay.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _stage == _Stage.waiting) _check();
  }

  Future<void> _pay() async {
    if (_stage != _Stage.choose) return;
    setState(() {
      _stage = _Stage.opening;
      _error = null;
    });
    try {
      final c = await _api.checkout(
          pharmacistId: widget.pharmacistId,
          topic: widget.topic,
          note: widget.note,
          startsAt: widget.startsAt,
          priceVersion: _fee.priceVersion,
          autoVoice: widget.autoVoice,
          attemptId: _attempt,
          quick: widget.quick,
          previousQuickSearchId: widget.previousQuickSearchId,
          gateway: _gateway);
      if (!mounted || _closed) return;
      if (widget.attachmentIds.isNotEmpty) {
        // Lỗi thì không mở cổng. Bấm lại là một thanh toán mới; 085 cho chuyển tệp từ thanh toán cũ chưa
        // thành yêu cầu sang thanh toán mới.
        await _store.linkToPayment(c.paymentId, widget.attachmentIds);
        if (!mounted || _closed) return;
      }
      setState(() {
        _checkout = c;
        _stage = _Stage.waiting;
      });
      // ponytail: không có hạn bỏ cuộc — BE đóng yêu cầu chưa trả sau 15 phút thành CANCELLED nên vòng hỏi tự dừng.
      _timer = Timer.periodic(widget.poll, (_) => _check());
      await _open(c.checkoutUrl);
    } on ConsultationFailure catch (e) {
      if (!mounted || _closed) return;
      final updated = e.updatedFee;
      if (updated != null) {
        final accepted = await showDialog<bool>(
          context: context,
          builder: (dialog) => AlertDialog(
            title: const Text('Giá đã thay đổi'),
            content: Text('${vnd(_fee.feeVnd)} → ${vnd(updated.feeVnd)}. Tiếp tục?'),
            actions: [
              TextButton(onPressed: () => Navigator.pop(dialog, false), child: const Text('Huỷ')),
              FilledButton(onPressed: () => Navigator.pop(dialog, true), child: const Text('Tiếp tục')),
            ],
          ),
        );
        if (!mounted || _closed) return;
        if (accepted != true) {
          _leave();
          return;
        }
        if (updated.feeVnd == 0) {
          _leave(ConsultationPaid(freeQuote: updated));
          return;
        }
        setState(() { _fee = updated; _stage = _Stage.choose; });
        await _pay();
        return;
      }
      setState(() {
        _stage = _Stage.choose;
        if (e.code == 4202) _attempt = newAttachmentId();
        _slotTaken = e.code == 4101;
        _error = widget.pharmacistId == null && e.code == 4004
            ? 'Hiện chưa có dược sĩ nào đang trực. Hãy thử lại sau ít phút hoặc đặt lịch.'
            : e.code == 4009
            ? 'Dược sĩ này hiện chưa nhận tư vấn. Hãy chọn dược sĩ khác.'
            : e.code >= 4300 || widget.startsAt == null
                ? e.message
                : bookingError(e);
      });
    }
  }

  /// Trang của cổng mở trong app (DFOI-330): máy không có trình duyệt vẫn trả được. Đóng trang thì hỏi ngay.
  Future<void> _open(String url) async {
    if (url.isEmpty) return;
    final open = widget.openUrl ??
        (Uri u) async {
          await showPaymentPage(context, u);
          _check();
          return true;
        };
    var ok = false;
    try {
      ok = await open(Uri.parse(url));
    } catch (_) {}
    if (!mounted || _closed) return;
    setState(() => _error = ok ? null : 'Không mở được trang thanh toán. Bấm "Mở lại trang thanh toán" để thử lại.');
  }

  /// Applies a terminal payment status returned by either polling or cancellation.
  bool _apply(ConsultationPaymentStatus status) {
    if ((status.status == 'PAID' || status.status == 'SETTLED') &&
        (status.sessionId != null || status.bookingId != null || status.planRequestId != null)) {
      _leave(ConsultationPaid(
          sessionId: status.sessionId, bookingId: status.bookingId, planRequestId: status.planRequestId));
      return true;
    }
    final refunded = status.status == 'REFUND_PENDING' || status.status == 'REFUNDED';
    if (!refunded && status.status != 'FAILED' && status.status != 'CANCELLED') return false;
    _timer?.cancel();
    setState(() {
      _stage = refunded ? _Stage.refunded : _Stage.failed;
      _refundReason = status.refundReason;
    });
    return true;
  }

  Future<void> _check({bool manual = false}) async {
    final c = _checkout;
    if (c == null || _checking || _cancelling || _closed || _stage != _Stage.waiting) return;
    _checking = true;
    try {
      final s = await _api.status(c.paymentId);
      if (!mounted || _closed || _cancelling || _stage != _Stage.waiting || _checkout != c) return;
      _apply(s);
    } on ConsultationFailure catch (e) {
      // Nhịp tự động im lặng; bấm tay thì báo.
      if (manual && mounted && !_closed && !_cancelling && _stage == _Stage.waiting && _checkout == c) {
        setState(() => _error = e.message);
      }
    } finally {
      _checking = false;
    }
  }

  Future<void> _cancelPayment() async {
    final c = _checkout;
    if (c == null || _cancelling || _closed || _stage != _Stage.waiting) return;
    setState(() {
      _cancelling = true;
      _error = null;
    });
    try {
      final status = await _api.cancel(c.paymentId);
      if (!mounted || _closed) return;
      if (!_apply(status)) {
        setState(() => _error = 'Chưa huỷ được: cổng vẫn báo đang chờ. Thử lại sau ít phút.');
      }
    } on ConsultationFailure catch (e) {
      if (mounted && !_closed) setState(() => _error = e.message);
    } finally {
      if (mounted && !_closed) setState(() => _cancelling = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
      // Back hệ thống/vuốt: dừng hỏi để một nhịp PAID muộn không pop thêm màn bên dưới.
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) {
          _closed = true;
          _timer?.cancel();
        }
      },
      child: _screen());

  Widget _screen() => Screen(
        masthead: Masthead(
            kicker: widget.startsAt == null ? 'THANH TOÁN · TƯ VẤN NGAY' : 'THANH TOÁN · LỊCH HẸN',
            title: widget.pharmacistName,
            back: _stage != _Stage.opening,
            onBack: _leave),
        body: switch (_stage) {
          _Stage.choose || _Stage.opening => _choose(),
          _Stage.waiting => _waiting(_checkout!),
          _Stage.refunded => _outcome(
              'Không tạo được yêu cầu',
              'Không tạo được yêu cầu: ${refundReasonText(_refundReason)} '
                  'Tiền sẽ được hoàn tự động về phương thức thanh toán ban đầu.',
              PrimaryButton('Đóng', onTap: () => _leave())),
          _Stage.failed => _outcome(
              'Thanh toán không thành công',
              'Giao dịch bị huỷ hoặc không thành công. Yêu cầu chưa được gửi và bạn chưa bị trừ tiền.',
              PrimaryButton('Thử lại',
                  onTap: () => setState(() {
                        _stage = _Stage.choose;
                        _error = null;
                        _checkout = null;
                        // Fresh idempotency attempt after a terminal failed/cancelled payment.
                        _attempt = newAttachmentId();
                      }))),
        },
      );

  Widget _choose() {
    final busy = _stage == _Stage.opening;
    final fee = _fee;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const SizedBox(height: 4),
      Text(vnd(fee.feeVnd), style: serif(28, weight: FontWeight.w600)),
      if (widget.slotLabel != null) ...[
        const SizedBox(height: 6),
        Text('Lịch hẹn ${widget.slotLabel}', style: serif(14, weight: FontWeight.w600)),
      ],
      if (widget.attachmentIds.isNotEmpty) ...[
        const SizedBox(height: 6),
        Text('Kèm ${widget.attachmentIds.length} tệp gửi dược sĩ', style: serif(13, color: T.n700)),
      ],
      const SizedBox(height: 10),
      Text('Tiền được giữ tới khi phiên kết thúc. Có sự cố trước khi bắt đầu thì hoàn tự động về phương thức thanh toán.',
          style: serif(12.5, color: T.n700, height: 1.45)),
      const SectionLabel('PHƯƠNG THỨC'),
      const InkRule(bottom: 4),
      for (final (code, name, sub) in paymentGateways)
        paymentRadio(name, sub, on: _gateway == code, tap: busy ? () {} : () => setState(() => _gateway = code)),
      if (_error != null) ...[
        const SizedBox(height: 16),
        Text(_error!, style: serif(13, color: T.red, height: 1.4)),
      ],
      const SizedBox(height: 18),
      if (_slotTaken)
        SecondaryButton('Chọn khung giờ khác', onTap: () => _leave())
      else
        PrimaryButton(busy ? 'Đang mở cổng thanh toán…' : 'Thanh toán ${vnd(fee.feeVnd)}', onTap: busy ? null : _pay),
    ]);
  }

  Widget _waiting(ConsultationCheckout c) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: T.green)),
          const SizedBox(width: 12),
          Expanded(child: Text('Đang chờ cổng thanh toán xác nhận', style: serif(17, weight: FontWeight.w600))),
        ]),
        const SizedBox(height: 10),
        Text('Hoàn tất thanh toán ở trang của cổng rồi quay lại đây. Mã giao dịch #${c.reference} · ${vnd(c.amount)}.',
            style: serif(13, color: T.n700, height: 1.5)),
        if (c.holdExpiresAt != null) ...[
          const SizedBox(height: 8),
          Text('Giữ chỗ đến ${bookingHour(c.holdExpiresAt!)}', style: serif(14, weight: FontWeight.w600)),
        ],
        if (c.qrCode != null) ...[
          const SizedBox(height: 18),
          Center(
              child: Container(
                  padding: const EdgeInsets.all(12),
                  color: Colors.white,
                  child: QrImageView(data: c.qrCode!, size: 200, padding: EdgeInsets.zero))),
        ],
        const SizedBox(height: 18),
        SecondaryButton('Mở lại trang thanh toán', onTap: _cancelling ? null : () => _open(c.checkoutUrl)),
        const SizedBox(height: 10),
        PrimaryButton('Tôi đã thanh toán — kiểm tra ngay', onTap: _cancelling ? null : () => _check(manual: true)),
        if (_error != null) ...[
          const SizedBox(height: 10),
          Text(_error!, style: serif(13, color: T.red, height: 1.4)),
        ],
        const SizedBox(height: 10),
        SecondaryButton(_cancelling ? 'Đang huỷ…' : 'Huỷ thanh toán', onTap: _cancelling ? null : _cancelPayment),
        const SizedBox(height: 4),
        GhostButton('Rời màn, thanh toán vẫn mở', onTap: () => _leave()),
        Text('Trả xong ở trang cổng sau khi rời màn thì yêu cầu vẫn được gửi.',
            style: serif(12, color: T.n700, height: 1.4)),
      ]);

  Widget _outcome(String title, String text, Widget action) =>
      Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const SizedBox(height: 8),
        PhosphorIcon(PhosphorIconsDuotone.warningCircle, size: 36, color: T.red),
        const SizedBox(height: 12),
        Text(title, style: serif(22, weight: FontWeight.w600)),
        const SizedBox(height: 8),
        Text(text, style: serif(14, color: T.n700, height: 1.5)),
        const SizedBox(height: 20),
        action,
      ]);
}
