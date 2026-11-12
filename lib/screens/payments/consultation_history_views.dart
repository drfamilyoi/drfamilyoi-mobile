// DFOI-310 · S54 lịch sử tư vấn & thanh toán, S58 biên nhận một phiên (bệnh nhân). Dữ liệu: 084.
import 'package:flutter/material.dart';
import '../../core/network/page_connection.dart';
import 'package:intl/intl.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';
import '../../features/consultation/call/call_models.dart';
import '../../features/consultation/consultation_api.dart';
import '../../features/consultation/consultation_checkout_api.dart' show refundReasonText;
import '../../features/payments/consultation_history_api.dart';
import '../../features/payments/invoice_pdf.dart';
import '../../features/subscription/subscription_api.dart' show vnd;
import '../../prototype/design.dart';
import '../consultation/booking_views.dart' show BookingPharmacist;

final _when = DateFormat('dd/MM/yyyy HH:mm');
String _at(DateTime d) => _when.format(d.toLocal());
String _minutes(int seconds) => '${(seconds / 60).ceil()} phút';

/// S54 · Lịch sử tư vấn & thanh toán.
class S54ConsultationHistory extends StatefulWidget {
  /// Chỉ test truyền vào.
  final HistoryApi? api;
  final DateTime Function()? now;
  const S54ConsultationHistory({super.key, this.api, this.now});
  @override
  State<S54ConsultationHistory> createState() => _S54State();
}

class _S54State extends State<S54ConsultationHistory> {
  late final HistoryApi _api = widget.api ?? HistoryApi();
  late final DateTime _thisMonth = vnMonthOf((widget.now ?? DateTime.now)());
  late DateTime _month = _thisMonth;
  String _filter = 'ALL';
  List<HistoryItem> _items = const [];
  String? _next;
  HistoryTotals? _totals;
  bool _loading = true;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load({bool more = false}) async {
    try {
      final page = await _api.list('PATIENT', filter: _filter, month: _month, before: more ? _next : null);
      final totals = more ? _totals : await _api.totals('PATIENT', _month);
      if (!mounted) return;
      setState(() {
        _items = more ? [..._items, ...page.items] : page.items;
        _next = page.nextBefore;
        _totals = totals;
        _loading = false;
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          _loading = false;
          _failed = true;
        });
      }
    }
  }

  void _reload({bool more = false}) {
    setState(() {
      _loading = true;
      _failed = false;
    });
    _load(more: more);
  }

  void _shift(int months) {
    _month = DateTime(_month.year, _month.month + months);
    _reload();
  }

  Widget _stat(String label, int? value) => Container(
        padding: const EdgeInsets.all(12),
        color: T.surface,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(label, style: serif(12, color: T.n700)),
          const SizedBox(height: 4),
          Text(value == null ? '—' : vnd(value), style: serif(17, weight: FontWeight.w600)),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final last = _month == _thisMonth;
    return Screen(
      onRefresh: _load,
      masthead: const Masthead(kicker: 'TƯ VẤN', title: 'Lịch sử thanh toán', back: true),
      body: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          GestureDetector(
              onTap: () => _shift(-1),
              child: const Padding(
                  padding: EdgeInsets.all(8), child: PhosphorIcon(PhosphorIconsDuotone.caretLeft, size: 18))),
          Expanded(
              child: Text('Tháng ${DateFormat('MM/yyyy').format(_month)}',
                  textAlign: TextAlign.center, style: serif(15, weight: FontWeight.w600))),
          GestureDetector(
              onTap: last ? null : () => _shift(1),
              child: Padding(
                  padding: const EdgeInsets.all(8),
                  child: PhosphorIcon(PhosphorIconsDuotone.caretRight, size: 18, color: last ? T.n400 : T.ink))),
        ]),
        const SizedBox(height: 10),
        Row(children: [
          Expanded(child: _stat('Đã chi', _totals?.spentVnd)),
          const SizedBox(width: 10),
          Expanded(child: _stat('Đã hoàn', _totals?.refundedVnd)),
        ]),
        const SizedBox(height: 14),
        Wrap(spacing: 8, children: [
          for (final (f, label) in const [('ALL', 'Tất cả'), ('COMPLETED', 'Hoàn thành'), ('REFUNDED', 'Hoàn tiền')])
            Chip2(label, selected: _filter == f, onTap: () {
              _filter = f;
              _reload();
            }),
        ]),
        if (_loading) const Padding(padding: EdgeInsets.only(top: 12), child: LinearProgressIndicator()),
        if (_failed)
          Padding(
            padding: const EdgeInsets.only(top: 16),
            child: Column(children: [
              Text('Chưa tải được lịch sử.', style: serif(14, color: T.n700)),
              GhostButton('Thử lại', onTap: () => _reload()),
            ]),
          ),
        if (!_loading && !_failed && _items.isEmpty)
          Padding(
              padding: const EdgeInsets.only(top: 24),
              child: Text('Chưa có phiên tư vấn nào trong tháng này.', style: serif(14, color: T.n700))),
        for (final i in _items) _HistoryCard(i,
            // Phiên dùng lượt không có biên nhận (không thanh toán).
            onTap: i.planCall ? null : () => go(context, 's58', i.paymentId)),
        if (_next != null && !_loading) GhostButton('Tải thêm', onTap: () => _reload(more: true)),
      ]),
    );
  }
}

class _HistoryCard extends StatelessWidget {
  final HistoryItem i;
  final VoidCallback? onTap;
  const _HistoryCard(this.i, {required this.onTap});

  @override
  Widget build(BuildContext context) => GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 14),
          decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: T.n300))),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            CircleAvatar(
              radius: 20,
              backgroundColor: T.greenTint2,
              backgroundImage: i.avatarUrl == null ? null : NetworkImage(i.avatarUrl!),
              child: i.avatarUrl == null
                  ? Text(i.counterpartName.isEmpty ? '?' : i.counterpartName.characters.last, style: serif(14))
                  : null,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(i.counterpartName, style: serif(15, weight: FontWeight.w600)),
                Text(
                    [
                      _at(i.paidAt),
                      if (i.channels.isNotEmpty) i.channels.map(channelLabel).join(', '),
                      if (i.durationSeconds != null) _minutes(i.durationSeconds!),
                    ].join(' · '),
                    style: serif(12, color: T.n600)),
                const SizedBox(height: 6),
                Tag(i.patientChip, bg: i.refunded ? T.greenTint : T.n200, fg: i.refunded ? T.green : T.n800),
              ]),
            ),
            if (i.planCall)
              Text(i.planLabel, key: ValueKey('history-plan-${i.sessionId}'),
                  style: serif(15, weight: FontWeight.w600, color: T.green))
            else
              Text(vnd(i.feeVnd),
                  style: serif(15,
                      weight: FontWeight.w600, decoration: i.struck ? TextDecoration.lineThrough : null)),
          ]),
        ),
      );
}

/// S58 · Biên nhận một phiên. Route arg: paymentId (String).
class S58ConsultationReceipt extends StatefulWidget {
  /// Chỉ test truyền vào.
  final HistoryApi? api;
  final String? paymentId;
  const S58ConsultationReceipt({super.key, this.api, this.paymentId});

  @override
  State<S58ConsultationReceipt> createState() => _S58State();
}

class _S58State extends State<S58ConsultationReceipt> {
  late final HistoryApi _api = widget.api ?? HistoryApi();
  String? _id;
  Future<HistoryDetail?>? _data;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_data != null) return;
    final arg = widget.paymentId ?? ModalRoute.of(context)?.settings.arguments;
    _id = arg is String ? arg : null;
    _data = _id == null ? Future.value(null) : _api.item(_id!);
  }

  Future<void> _invoice(Map<String, dynamic> invoice) async {
    try {
      await shareInvoicePdf(invoice, pharmacistCopy: false);
    } catch (_) {
      toast('Chưa mở được hoá đơn.', error: true);
    }
  }

  Widget _row(String k, String v) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(width: 110, child: Text(k, style: serif(13, color: T.n700))),
          Expanded(child: Text(v, style: serif(13.5))),
        ]),
      );

  Widget _body(HistoryDetail d) {
    final i = d.item;
    final r = d.refund;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Tag(moneyStatusLabel(i.money), bg: i.refunded ? T.greenTint : T.n200, fg: i.refunded ? T.green : T.n800),
      const SizedBox(height: 10),
      _row('Dược sĩ', i.counterpartName),
      if (i.startedAt != null) _row('Bắt đầu', _at(i.startedAt!)),
      if (i.durationSeconds != null) _row('Thời lượng phiên', _minutes(i.durationSeconds!)),
      if (i.sessionId != null) _CallTotals(i.sessionId!, row: _row),
      if (i.channels.isNotEmpty) _row('Hình thức', i.channels.map(channelLabel).join(', ')),
      const InkRule(),
      _row('Phí tư vấn', vnd(i.feeVnd)),
      _row('Đã thanh toán',
          [vnd(i.amountPaidVnd), gatewayLabel(i.gateway), if (d.paidRef != null) d.paidRef!, _at(i.paidAt)].join(' · ')),
      if (r != null)
        _row(
            r.done ? 'Đã hoàn' : 'Đang hoàn',
            [
              '${vnd(i.amountPaidVnd)} về ${gatewayLabel(r.destination)}',
              if (r.at != null) _at(r.at!),
              r.reason == 'COMPLAINT' ? 'Khiếu nại ${r.complaintReference ?? ''}'.trim() : refundReasonText(r.reason),
            ].join(' · ')),
      _row('Thực trả', vnd(d.finalPaidVnd)),
      const SizedBox(height: 16),
      if (d.invoice != null) SecondaryButton('Xem hoá đơn (PDF)', onTap: () => _invoice(d.invoice!)),
      if (d.canRate) ...[
        const SizedBox(height: 8),
        PrimaryButton('Đánh giá dược sĩ', onTap: () => go(context, 's35', i.sessionId)),
      ],
      if (i.sessionStatus == 'COMPLETED' && i.money == MoneyStatus.settled)
        GhostButton('Báo cáo sự cố', onTap: () => go(context, 's42', i.sessionId)),
      if (i.counterpartId != null)
        GhostButton('Đặt lại', onTap: () => go(context, 's55', BookingPharmacist(i.counterpartId!, i.counterpartName))),
    ]);
  }

  @override
  Widget build(BuildContext context) => Screen(
        masthead: const Masthead(kicker: 'TƯ VẤN', title: 'Biên nhận', back: true),
        body: FutureBuilder<HistoryDetail?>(
          future: _data,
          builder: (context, snap) {
            if (_id != null && !snap.hasData &&
                (snap.hasError || PageConnection.of(context)?.offline == true)) {
              return ConnectionRetry(
                message: 'Chưa tải được biên nhận.',
                onRetry: () => setState(() => _data = _api.item(_id!)),
              );
            }
            if (snap.connectionState != ConnectionState.done) return const LinearProgressIndicator();
            final d = snap.data;
            if (d == null) {
              return Column(children: [
                Text('Không tìm thấy phiên này.', style: serif(14, color: T.n700)),
                GhostButton('Quay lại', onTap: () => Navigator.of(context).maybePop()),
              ]);
            }
            return _body(d);
          },
        ),
      );
}

/// DFOI-367: tổng thời gian gọi và số cuộc gọi của phiên, từ máy chủ.
class _CallTotals extends StatefulWidget {
  final String sessionId;
  final Widget Function(String k, String v) row;
  const _CallTotals(this.sessionId, {required this.row});
  @override
  State<_CallTotals> createState() => _CallTotalsState();
}

class _CallTotalsState extends State<_CallTotals> {
  late final Future<CallLog> _future = ConsultationApi().callLog(widget.sessionId);
  @override
  Widget build(BuildContext context) {
    final row = widget.row;
    return FutureBuilder<CallLog>(
        future: _future,
        builder: (context, snap) {
          final log = snap.data;
          if (log == null || log.count == 0) return const SizedBox.shrink();
          return row('Thời gian gọi', '${formatCallDuration(log.totalConnectedSeconds)} · ${log.count} cuộc gọi');
        },
      );
  }
}
