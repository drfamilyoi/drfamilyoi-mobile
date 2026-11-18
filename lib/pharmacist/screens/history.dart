// DFOI-310 · Lịch sử từng phiên của dược sĩ (P28) và thu nhập một phiên (P52), đọc qua RPC của 084.
// Phí nền tảng / thực nhận của một phiên lấy nguyên từ hoá đơn (BR-new-18).
import 'package:flutter/material.dart';
import '../../core/network/page_connection.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';
import '../../features/payments/consultation_history_api.dart';
import '../../features/payments/invoice_pdf.dart';
import '../design.dart';

String _two(int n) => n.toString().padLeft(2, '0');
String _vnAt(DateTime d) {
  final v = d.toUtc().add(const Duration(hours: 7));
  return '${_two(v.day)}/${_two(v.month)} ${_two(v.hour)}:${_two(v.minute)}';
}

String _pct(double r) => '${(r * 100).round()}%';

Widget _pill(HistoryItem i) => switch (i.money) {
      MoneyStatus.reversed => Pill.alert(i.pharmacistChip),
      MoneyStatus.settled => Pill(i.pharmacistChip),
      _ => Pill.neutral(i.pharmacistChip),
    };

/// 28 · Lịch sử từng phiên (UC 78).
class P28ConsultationHistory extends StatefulWidget {
  /// Chỉ test truyền vào.
  final HistoryApi? api;
  final DateTime Function()? now;
  const P28ConsultationHistory({super.key, this.api, this.now});
  @override
  State<P28ConsultationHistory> createState() => _P28State();
}

class _P28State extends State<P28ConsultationHistory> {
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
      final page = await _api.list('PHARMACIST', filter: _filter, month: _month, before: more ? _next : null);
      final totals = more ? _totals : await _api.totals('PHARMACIST', _month);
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

  Widget _row(HistoryItem i) {
    final reversed = i.money == MoneyStatus.reversed;
    return GestureDetector(
      onTap: () => go(context, 'p52', i.paymentId),
      behavior: HitTestBehavior.opaque,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 12),
        decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: T.n300))),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(i.counterpartName, style: serif(14.5, weight: FontWeight.w600)),
              Text(_vnAt(i.paidAt), style: serif(12, color: T.n700)),
              if (i.channels.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 3),
                  child: Text(i.channels.map(channelLabel).join(', '),
                      style: serif(13, color: T.n700)),
                ),
              const SizedBox(height: 4),
              _pill(i),
            ]),
          ),
          money(reversed ? '−${vnd(i.feeVnd)}' : vnd(i.feeVnd),
              size: 15, w: FontWeight.w600, color: reversed ? T.red : (i.refunded ? T.n600 : T.ink)),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = _totals;
    final last = _month == _thisMonth;
    final payDay = DateTime(_month.year, _month.month + 1, 5);
    return PScreen(
      onRefresh: _load,
      top: PharmTopBar(kicker: 'History · UC 78', title: 'Lịch sử từng phiên', back: true, onBack: () => back(context)),
      body: gap(14, [
        Row(children: [
          GestureDetector(
              onTap: () => _shift(-1),
              child: const Padding(
                  padding: EdgeInsets.all(8), child: PhosphorIcon(PhosphorIconsDuotone.caretLeft, size: 18))),
          Expanded(
              child: Text('Tháng ${_two(_month.month)}/${_month.year}',
                  textAlign: TextAlign.center, style: serif(15, weight: FontWeight.w600))),
          GestureDetector(
              onTap: last ? null : () => _shift(1),
              child: Padding(
                  padding: const EdgeInsets.all(8),
                  child: PhosphorIcon(PhosphorIconsDuotone.caretRight, size: 18, color: last ? T.n400 : T.ink))),
        ]),
        cellGrid(cols: 3, [
          statCell('Thu nhập', t == null ? '—' : vnd(t.earnedVnd)),
          statCell('Phí nền tảng ${t == null ? '' : _pct(t.commissionRate)}', t == null ? '—' : vnd(t.commissionVnd)),
          statCell('Dự kiến ${_two(payDay.day)}/${_two(payDay.month)}', t == null ? '—' : vnd(t.netVnd),
              valueColor: T.primary),
        ]),
        NavRow('Xem chuyển khoản', onTap: () => go(context, 'p30')),
        chips([
          for (final (f, label) in const [('ALL', 'Tất cả'), ('COMPLETED', 'Đã ghi nhận'), ('REFUNDED', 'Hoàn tiền')])
            Chip2(label, selected: _filter == f, onTap: () {
              _filter = f;
              _reload();
            }),
        ]),
        if (_loading) const LinearProgressIndicator(color: T.primary),
        if (_failed)
          Column(children: [
            Text('Chưa tải được lịch sử.', style: serif(14, color: T.n700)),
            Btn.outline('Thử lại', onTap: () => _reload()),
          ]),
        if (!_loading && !_failed && _items.isEmpty)
          Text('Chưa có phiên nào trong tháng này.', style: serif(14, color: T.n700)),
        Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [for (final i in _items) _row(i)]),
        if (_next != null && !_loading) Btn.outline('Tải thêm', onTap: () => _reload(more: true)),
      ]),
      footer: footnote('Thu nhập tháng là tổng các phiên đã chốt, trừ phiên hoàn theo khiếu nại, cộng điều chỉnh. '
          'Hệ thống tự chuyển từ ngày 05 tháng sau, sau phí nền tảng.'),
    );
  }
}

/// 52 · Thu nhập một phiên. Route arg: paymentId (String).
class P52ConsultationEarning extends StatefulWidget {
  /// Chỉ test truyền vào.
  final HistoryApi? api;
  final String? paymentId;
  const P52ConsultationEarning({super.key, this.api, this.paymentId});
  @override
  State<P52ConsultationEarning> createState() => _P52State();
}

class _P52State extends State<P52ConsultationEarning> {
  late final HistoryApi _api = widget.api ?? HistoryApi();
  Future<HistoryDetail?>? _data;
  String? _paymentId;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_data != null) return;
    final arg = widget.paymentId ?? ModalRoute.of(context)?.settings.arguments;
    _paymentId = arg is String ? arg : null;
    _data = _paymentId == null ? Future.value(null) : _api.item(_paymentId!);
  }

  Future<void> _invoice(Map<String, dynamic> invoice) async {
    try {
      await shareInvoicePdf(invoice, pharmacistCopy: true);
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Chưa mở được hoá đơn.')));
    }
  }

  Widget _body(HistoryDetail d) {
    final i = d.item;
    return gap(12, [
      Row(children: [
        Expanded(child: Text(i.counterpartName, style: serif(17, weight: FontWeight.w600))),
        _pill(i),
      ]),
      Text(_vnAt(i.paidAt), style: serif(12.5, color: T.n700)),
      Column(children: [
        KV('Phí tư vấn', money(vnd(i.feeVnd))),
        if (d.commissionVnd != null) ...[
          KV('Phí nền tảng ${_pct(d.commissionRate ?? 0.3)}', money('−${vnd(d.commissionVnd!)}')),
          KV.total('Thực nhận', money(vnd(d.netVnd ?? 0), color: T.primary, size: 16, w: FontWeight.w600)),
        ] else
          KV('Phí nền tảng', Text('Tính khi phiên hoàn tất', style: serif(13, color: T.n600))),
      ]),
      if (i.money == MoneyStatus.reversed)
        Text(
            'Phiên đã hoàn cho bệnh nhân theo khiếu nại${i.complaintReference == null ? '' : ' ${i.complaintReference}'}; '
            'khoản trừ ghi vào thu nhập của tháng hoàn.',
            style: serif(12.5, color: T.redDeep)),
      if (i.payoutId != null)
        NavRow('Kỳ chuyển khoản${i.payoutStatus == 'PAID' ? ' · đã chuyển' : ''}', onTap: () => go(context, 'p33', i.payoutId)),
      if (d.invoice != null) Btn.outline('Xem hoá đơn (PDF)', onTap: () => _invoice(d.invoice!)),
    ]);
  }

  @override
  Widget build(BuildContext context) => PScreen(
        top: PharmTopBar(kicker: 'Earning · UC 78', title: 'Thu nhập phiên', back: true, onBack: () => back(context)),
        body: FutureBuilder<HistoryDetail?>(
          future: _data,
          builder: (context, snap) {
            if (_paymentId != null && !snap.hasData &&
                (snap.hasError || PageConnection.of(context)?.offline == true)) {
              return ConnectionRetry(
                message: 'Chưa tải được thu nhập của phiên tư vấn.',
                onRetry: () => setState(() => _data = _api.item(_paymentId!)),
              );
            }
            if (snap.connectionState != ConnectionState.done) {
              return const Center(child: CircularProgressIndicator(color: T.primary));
            }
            if (snap.hasError || snap.data == null) {
              return Text(snap.hasError ? 'Chưa tải được dữ liệu.' : 'Không tìm thấy phiên này.',
                  style: serif(14, color: T.n700));
            }
            return _body(snap.data!);
          },
        ),
      );
}
