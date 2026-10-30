// DFOI-308 · Trả trước một phiên tư vấn (BR-new-6). Mở từ bảng gửi yêu cầu của S31 và từ S55; trả về
// [ConsultationPaid] khi BE xác nhận và đã tạo yêu cầu/lịch hẹn, null khi người dùng rời màn hoặc khung giờ
// vừa bị đặt. Trang cổng (WebView trong app, DFOI-330) quay về chưa phải là đã trả: chỉ `GET /payments/{id}` nói PAID.
// DFOI-335: tệp kèm ghi chú tải lên trước checkout và gắn vào thanh toán ngay sau đó, trước khi mở cổng —
// yêu cầu/lịch hẹn chỉ có khi đã trả, nên dược sĩ không bao giờ thấy ghi chú thiếu tệp.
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
  final String? sessionId, bookingId;
  const ConsultationPaid({this.sessionId, this.bookingId});
}

class ConsultationPaymentView extends StatefulWidget {
  final String pharmacistId, pharmacistName, topic;
  final String? note, startsAt, slotLabel;
  final ConsultationFee fee;
  final List<PickedAttachment> attachments;

  /// Chỉ test truyền vào.
  final ConsultationCheckoutApi? api;
  final ConsultationAttachmentStore? store;
  final Future<bool> Function(Uri)? openUrl;
  final Duration poll;
  const ConsultationPaymentView({
    super.key,
    required this.pharmacistId,
    required this.pharmacistName,
    required this.fee,
    required this.topic,
    this.note,
    this.startsAt,
    this.slotLabel,
    this.attachments = const [],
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
  // Tệp đã tải lên (theo thứ tự [ConsultationPaymentView.attachments]): bấm thanh toán lại không tải lại.
  final _uploaded = <String>[];
  bool _uploading = false;
  String _gateway = 'VNPAY';
  _Stage _stage = _Stage.choose;
  String? _error, _refundReason;
  bool _slotTaken = false, _checking = false, _closed = false;
  ConsultationCheckout? _checkout;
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
      if (_uploaded.length < widget.attachments.length) {
        setState(() => _uploading = true);
        for (final f in widget.attachments.skip(_uploaded.length)) {
          _uploaded.add((await _store.upload(f)).id);
          if (!mounted || _closed) return;
        }
        setState(() => _uploading = false);
      }
      final c = await _api.checkout(
          pharmacistId: widget.pharmacistId,
          topic: widget.topic,
          note: widget.note,
          startsAt: widget.startsAt,
          gateway: _gateway);
      if (!mounted || _closed) return;
      if (_uploaded.isNotEmpty) {
        // Lỗi thì không mở cổng: thanh toán PENDING này bỏ đi (BE huỷ sau 15 phút), tệp chưa gắn nên lần
        // bấm sau gắn lại được vào thanh toán mới.
        await _store.linkToPayment(c.paymentId, _uploaded);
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
      setState(() {
        _uploading = false;
        _stage = _Stage.choose;
        _slotTaken = e.code == 4101;
        _error = e.code == 4009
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

  Future<void> _check({bool manual = false}) async {
    final c = _checkout;
    if (c == null || _checking || _closed || _stage != _Stage.waiting) return;
    _checking = true;
    try {
      final s = await _api.status(c.paymentId);
      if (!mounted || _closed) return;
      if ((s.status == 'PAID' || s.status == 'SETTLED') && (s.sessionId != null || s.bookingId != null)) {
        _leave(ConsultationPaid(sessionId: s.sessionId, bookingId: s.bookingId));
        return;
      }
      final refunded = s.status == 'REFUND_PENDING' || s.status == 'REFUNDED';
      if (!refunded && s.status != 'FAILED' && s.status != 'CANCELLED') return; // PENDING, PAID chưa gắn phiên, lạ: hỏi tiếp
      _timer?.cancel();
      setState(() {
        _stage = refunded ? _Stage.refunded : _Stage.failed;
        _refundReason = s.refundReason;
      });
    } on ConsultationFailure catch (e) {
      // Nhịp tự động im lặng; bấm tay thì báo.
      if (manual && mounted && !_closed) setState(() => _error = e.message);
    } finally {
      _checking = false;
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
                        _uploaded.clear(); // đã gắn vào thanh toán hỏng: tải lại thành tệp mới
                      }))),
        },
      );

  Widget _choose() {
    final busy = _stage == _Stage.opening;
    final fee = widget.fee;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('Hạng ${fee.tier} · ${fee.times}', style: serif(13, color: T.n700)),
      const SizedBox(height: 4),
      Text(vnd(fee.feeVnd), style: serif(28, weight: FontWeight.w600)),
      if (widget.slotLabel != null) ...[
        const SizedBox(height: 6),
        Text('Lịch hẹn ${widget.slotLabel}', style: serif(14, weight: FontWeight.w600)),
      ],
      if (widget.attachments.isNotEmpty) ...[
        const SizedBox(height: 6),
        Text('Kèm ${widget.attachments.length} tệp gửi dược sĩ', style: serif(13, color: T.n700)),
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
        PrimaryButton(
            _uploading
                ? 'Đang tải tệp lên…'
                : busy
                    ? 'Đang mở cổng thanh toán…'
                    : 'Thanh toán ${vnd(fee.feeVnd)}',
            onTap: busy ? null : _pay),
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
        SecondaryButton('Mở lại trang thanh toán', onTap: () => _open(c.checkoutUrl)),
        const SizedBox(height: 10),
        PrimaryButton('Tôi đã thanh toán — kiểm tra ngay', onTap: () => _check(manual: true)),
        if (_error != null) ...[
          const SizedBox(height: 10),
          Text(_error!, style: serif(13, color: T.red, height: 1.4)),
        ],
        const SizedBox(height: 10),
        // ponytail: rời màn không huỷ thanh toán; trả xong muộn thì yêu cầu vẫn được tạo và hiện ở S31.
        GhostButton('Huỷ', onTap: () => _leave()),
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
