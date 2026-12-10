// DFOI-310 · Lịch sử từng phiên của dược sĩ (P28) và thu nhập một phiên (P52), đọc qua RPC của 084.
// Phí nền tảng / thực nhận của một phiên lấy nguyên từ hoá đơn (BR-new-18).
import 'package:flutter/material.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';

import '../../core/network/page_connection.dart';
import '../../features/consultation/consultation_checkout_api.dart'
    show refundReasonText;
import '../../core/ui/paged_list.dart';
import '../../features/payments/consultation_history_api.dart';
import '../../features/payments/invoice_pdf.dart';
import '../../features/profile/profile_service.dart' show initials;
import '../data/order_history_repo.dart';
import '../design.dart';
import 'order_history.dart';

String _two(int n) => n.toString().padLeft(2, '0');
DateTime _vn(DateTime d) => d.toUtc().add(const Duration(hours: 7));

String _vnAt(DateTime d, {bool fullDate = false}) {
  final v = _vn(d);
  final date = '${_two(v.day)}/${_two(v.month)}';
  final time = '${_two(v.hour)}:${_two(v.minute)}';
  return fullDate ? '$date/${v.year} · $time' : '$date · $time';
}

String _participant(HistoryItem item) =>
    item.counterpartName.trim().isEmpty ? 'Bệnh nhân' : item.counterpartName;

String _duration(int seconds) {
  final minutes = seconds ~/ 60;
  final hours = minutes ~/ 60;
  final remainingMinutes = minutes % 60;
  final remainder = seconds % 60;
  return [
    if (hours > 0) '$hours giờ',
    if (remainingMinutes > 0) '$remainingMinutes phút',
    if (remainder > 0 || minutes == 0) '$remainder giây',
  ].join(' ');
}

String _pct(double r) => '${(r * 100).round()}%';

String _status(HistoryItem item) => switch (item.money) {
  MoneyStatus.refunding => 'Đang hoàn tiền',
  MoneyStatus.refunded => 'Đã hoàn tiền',
  MoneyStatus.refundedComplaint => 'Hoàn tiền theo khiếu nại',
  _ => item.pharmacistChip,
};

Color _statusColor(HistoryItem item) => switch (item.money) {
  MoneyStatus.settled => T.greenDeep,
  MoneyStatus.reversed => T.redDeep,
  _ => T.n700,
};

/// 28 · Lịch sử từng phiên (UC 78).
class P28ConsultationHistory extends StatefulWidget {
  /// Chỉ test truyền vào.
  final HistoryApi? api;
  final DateTime Function()? now;
  final PharmacyOrderHistoryRepository orderRepository;
  const P28ConsultationHistory({
    super.key,
    this.api,
    this.now,
    this.orderRepository = const PharmacyOrderHistoryRepository(),
  });
  @override
  State<P28ConsultationHistory> createState() => _P28State();
}

class _P28State extends State<P28ConsultationHistory> {
  late final HistoryApi _api = widget.api ?? HistoryApi();
  late final DateTime _thisMonth = vnMonthOf((widget.now ?? DateTime.now)());
  late DateTime _month = _thisMonth;
  String _filter = 'ALL';
  bool _showOrders = false;
  List<HistoryItem> _items = const [];
  String? _next;
  HistoryTotals? _totals;
  bool _loading = true;
  bool _failed = false;
  bool _loadingMore = false;
  String? _moreError;
  int _request = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load({bool more = false, bool reset = false}) async {
    if (more && (_loading || _next == null)) return;
    final request = ++_request;
    final cursor = more ? _next : null;
    final month = _month;
    final filter = _filter;
    setState(() {
      _loading = true;
      _loadingMore = more;
      _failed = false;
      _moreError = null;
      if (reset) {
        _items = const [];
        _next = null;
      }
    });
    try {
      final (page, totals) = await (
        _api.list('PHARMACIST', filter: filter, month: month, before: cursor),
        more
            ? Future<HistoryTotals?>.value(_totals)
            : _api.totals('PHARMACIST', month),
      ).wait;
      if (!mounted || request != _request) return;
      if (more && page.nextBefore == cursor) {
        throw StateError('History cursor did not advance');
      }
      setState(() {
        final seen = <String>{
          if (more)
            for (final row in _items) row.paymentId,
        };
        _items = [
          if (more) ..._items,
          for (final row in page.items)
            if (seen.add(row.paymentId)) row,
        ];
        _next = page.nextBefore;
        _totals = totals;
        _loading = false;
        _loadingMore = false;
      });
    } catch (_) {
      if (!mounted || request != _request) return;
      setState(() {
        _loading = false;
        _loadingMore = false;
        _failed = !more;
        if (more) _moreError = 'Chưa tải được thêm phiên tư vấn.';
      });
    }
  }

  void _shift(int months) {
    _month = DateTime(_month.year, _month.month + months);
    _totals = null;
    _load(reset: true);
  }

  Widget _row(HistoryItem item) {
    final reversed = item.money == MoneyStatus.reversed;
    final amount = reversed ? '−${vnd(item.feeVnd)}' : vnd(item.feeVnd);
    final amountColor = reversed
        ? T.redDeep
        : item.refunded
        ? T.n700
        : T.ink;
    final channels = item.channels.map(channelLabel).join(', ');
    return ShellCard(
      key: ValueKey('earning-${item.paymentId}'),
      color: T.ground,
      radius: 12,
      padding: EdgeInsets.zero,
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => go(context, 'p52', item.paymentId),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 13, horizontal: 12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ExcludeSemantics(
                child: Avatar(
                  initials(_participant(item)),
                  size: 36,
                  url: item.avatarUrl,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          flex: 3,
                          child: Text(
                            _participant(item),
                            style: serif(
                              15,
                              weight: FontWeight.w700,
                              height: 1.3,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Flexible(
                          flex: 2,
                          child: Align(
                            alignment: AlignmentDirectional.topEnd,
                            child: Text(
                              amount,
                              textAlign: TextAlign.end,
                              style:
                                  serif(
                                    14,
                                    weight: FontWeight.w700,
                                    color: amountColor,
                                    tabular: true,
                                  ).copyWith(
                                    decoration: item.struck
                                        ? TextDecoration.lineThrough
                                        : null,
                                  ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      [
                        _vnAt(item.paidAt),
                        if (channels.isNotEmpty) channels,
                      ].join(' · '),
                      style: serif(13, color: T.n700),
                    ),
                    const SizedBox(height: 5),
                    Text(
                      _status(item),
                      style: serif(
                        13,
                        weight: FontWeight.w600,
                        color: _statusColor(item),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              const ExcludeSemantics(
                child: Icon(
                  PhosphorIconsRegular.caretRight,
                  size: 15,
                  color: T.n700,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _summary() {
    final totals = _totals;
    return ShellCard(
      color: T.tint,
      radius: 16,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PharmIllustratedContent(
            art: ClinicalArt.pharmacistEarnings,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Ước tính sau phí',
                  style: serif(14, color: T.greenDeep, weight: FontWeight.w600),
                ),
                const SizedBox(height: 4),
                money(
                  totals == null ? '—' : vnd(totals.netVnd),
                  size: 28,
                  w: FontWeight.w700,
                ),
              ],
            ),
          ),
          const Divider(height: 14, color: T.n200),
          KV(
            'Thu nhập ghi nhận',
            money(totals == null ? '—' : vnd(totals.earnedVnd)),
            pad: 6,
          ),
          KV(
            totals == null
                ? 'Phí nền tảng'
                : 'Phí nền tảng ${_pct(totals.commissionRate)}',
            money(totals == null ? '—' : vnd(totals.commissionVnd)),
            pad: 6,
            bottom: BorderSide.none,
          ),
        ],
      ),
    );
  }

  Widget _sectionPicker() => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Wrap(
      spacing: 8,
      children: [
        for (final (orders, label) in const [
          (false, 'Tư vấn'),
          (true, 'Đơn thuốc'),
        ])
          ChoiceChip(
            label: Text(label),
            selected: orders == _showOrders,
            selectedColor: T.tint,
            backgroundColor: T.shell,
            showCheckmark: false,
            side: BorderSide(color: orders == _showOrders ? T.tint : T.n200),
            labelStyle: serif(
              14,
              color: orders == _showOrders ? T.greenDeep : T.n700,
              weight: FontWeight.w600,
            ),
            materialTapTargetSize: MaterialTapTargetSize.padded,
            onSelected: (selected) {
              if (selected) setState(() => _showOrders = orders);
            },
          ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) => _showOrders
      ? PharmacyOrderHistoryScreen(
          month: _thisMonth,
          sectionPicker: _sectionPicker(),
          repository: widget.orderRepository,
        )
      : _consultations(context);

  Widget _consultations(BuildContext context) => PScreen(
    bg: T.shell,
    onRefresh: _load,
    top: PharmTopBar(
      kicker: '',
      title: 'Lịch sử từng phiên',
      back: true,
      onBack: () => back(context),
    ),
    slivers: [
      SliverToBoxAdapter(
        child: PharmTabContent(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _sectionPicker(),
              Row(
                children: [
                  IconButton(
                    tooltip: 'Tháng trước',
                    onPressed: () => _shift(-1),
                    icon: const Icon(PhosphorIconsRegular.caretLeft, size: 20),
                  ),
                  Expanded(
                    child: Semantics(
                      header: true,
                      child: Text(
                        'Tháng ${_two(_month.month)}/${_month.year}',
                        textAlign: TextAlign.center,
                        style: serif(15, weight: FontWeight.w700),
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Tháng sau',
                    onPressed: _month == _thisMonth ? null : () => _shift(1),
                    icon: const Icon(PhosphorIconsRegular.caretRight, size: 20),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              _summary(),
              const SizedBox(height: 4),
              PharmLinkRow(
                icon: PhosphorIconsRegular.bank,
                title: 'Lịch sử chuyển khoản',
                onTap: () => go(context, 'p30'),
              ),
              const Divider(height: 1, color: T.n200),
              const SizedBox(height: 12),
              const SectionHead('Phiên tư vấn'),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  for (final (filter, label) in const [
                    ('ALL', 'Tất cả'),
                    ('COMPLETED', 'Đã ghi nhận'),
                    ('REFUNDED', 'Hoàn tiền'),
                  ])
                    ChoiceChip(
                      label: Text(label),
                      selected: _filter == filter,
                      selectedColor: T.primary,
                      backgroundColor: T.shell,
                      showCheckmark: false,
                      shape: const StadiumBorder(),
                      materialTapTargetSize: MaterialTapTargetSize.padded,
                      visualDensity: VisualDensity.standard,
                      side: BorderSide(
                        color: _filter == filter ? Colors.transparent : T.n200,
                      ),
                      labelStyle: serif(
                        13,
                        weight: FontWeight.w600,
                        color: _filter == filter ? T.shell : T.n700,
                      ),
                      onSelected: (selected) {
                        if (!selected || filter == _filter) return;
                        _filter = filter;
                        _load(reset: true);
                      },
                    ),
                ],
              ),
              if (_loading && !_loadingMore)
                const LinearProgressIndicator(color: T.primary),
              if (_failed)
                ConnectionRetry(
                  message: 'Chưa tải được lịch sử.',
                  onRetry: _load,
                ),
              if (!_loading && !_failed && _items.isEmpty) ...[
                const SizedBox(height: 8),
                ShellCard(
                  color: T.ground,
                  child: Text(
                    _filter == 'ALL'
                        ? 'Chưa có phiên nào trong tháng này.'
                        : 'Chưa có phiên nào theo bộ lọc này.',
                    style: serif(14, color: T.n700),
                  ),
                ),
              ],
              if (_items.isNotEmpty) const SizedBox(height: 8),
            ],
          ),
        ),
      ),
      if (_items.isNotEmpty)
        PagedSliverList(
          itemCount: _items.length,
          itemBuilder: (_, index) => PharmTabContent(
            child: Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: _row(_items[index]),
            ),
          ),
          footer: _failed || (_loading && !_loadingMore)
              ? null
              : PharmTabContent(
                  child: PageContinuation(
                    key: ValueKey((_month, _filter)),
                    hasMore: _next != null,
                    loading: _loadingMore,
                    error: _moreError,
                    onLoad: () => _load(more: true),
                  ),
                ),
        ),
    ],
  );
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
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('Chưa mở được hóa đơn.')));
      }
    }
  }

  Widget _section(String label, List<Widget> rows, {Widget? action}) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const Divider(height: 20, color: T.n200),
      Semantics(
        header: true,
        child: Text(label, style: serif(16, weight: FontWeight.w700)),
      ),
      const SizedBox(height: 4),
      ...rows,
      ?action,
    ],
  );

  Widget _line(String label, String value, {bool selectable = false}) => KV(
    label,
    selectable
        ? SelectableText(
            value,
            textAlign: TextAlign.end,
            style: serif(14, tabular: true),
          )
        : Text(
            value,
            textAlign: TextAlign.end,
            style: serif(14, tabular: true),
          ),
    pad: 6,
    size: 14,
    bottom: BorderSide.none,
  );

  Widget _body(HistoryDetail detail) {
    final item = detail.item;
    final net = detail.netVnd;
    final settled = item.money == MoneyStatus.settled && net != null;
    final reversed = item.money == MoneyStatus.reversed;
    final refund = detail.refund;
    final reason = refund?.reason ?? item.refundReason;
    final refundedAt = refund?.at ?? item.refundedAt;
    final complaint = refund?.complaintReference ?? item.complaintReference;
    final payoutAt = item.payoutPaidAt;
    final startedAt = item.startedAt;
    final endedAt = item.endedAt;
    final duration = item.durationSeconds;
    final refundDone = refund?.done == true || item.struck || reversed;
    final hasSessionInfo =
        startedAt != null ||
        endedAt != null ||
        duration != null ||
        item.bookingId != null ||
        item.channels.isNotEmpty;
    final fee = detail.commissionVnd;
    final rate = detail.commissionRate;
    final paymentRef = detail.paidRef;
    final invoiceRef = item.invoiceReference;
    final invoice = detail.invoice;
    final payoutId = item.payoutId;
    return PharmTabContent(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              ExcludeSemantics(
                child: Avatar(
                  initials(_participant(item)),
                  size: 40,
                  url: item.avatarUrl,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  _participant(item),
                  style: serif(17, weight: FontWeight.w700),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Text(
            settled ? 'Thu nhập sau phí' : 'Phí phiên tư vấn',
            style: serif(13, color: T.n700, weight: FontWeight.w600),
          ),
          money(vnd(settled ? net : item.feeVnd), size: 29, w: FontWeight.w700),
          const SizedBox(height: 4),
          Text(
            settled && item.payoutStatus == 'PAID'
                ? 'Đã chuyển khoản'
                : _status(item),
            style: serif(
              14,
              color: _statusColor(item),
              weight: FontWeight.w600,
            ),
          ),
          if (settled || fee != null || (reversed && net != null))
            _section('Đối soát thu nhập', [
              if (settled) _line('Phí tư vấn', vnd(item.feeVnd)),
              if (fee != null)
                _line(
                  'Phí nền tảng${rate == null ? '' : ' ${_pct(rate)}'}',
                  '−${vnd(fee)}',
                ),
              if (reversed && net != null)
                _line('Thu nhập trước điều chỉnh', vnd(net)),
            ]),
          if (hasSessionInfo)
            _section('Thông tin phiên', [
              if (item.bookingId != null) _line('Loại phiên', 'Theo lịch hẹn'),
              if (item.channels.isNotEmpty)
                _line('Hình thức', item.channels.map(channelLabel).join(', ')),
              if (startedAt != null)
                _line(
                  item.sessionId == null ? 'Giờ hẹn' : 'Bắt đầu',
                  _vnAt(startedAt, fullDate: true),
                ),
              if (endedAt != null)
                _line('Kết thúc', _vnAt(endedAt, fullDate: true)),
              if (duration != null && duration >= 0)
                _line('Thời lượng phiên', _duration(duration)),
            ]),
          _section('Thanh toán của bệnh nhân', [
            if (item.amountPaidVnd != item.feeVnd)
              _line('Số tiền đã thanh toán', vnd(item.amountPaidVnd)),
            if (item.gateway.isNotEmpty)
              _line('Phương thức', gatewayLabel(item.gateway)),
            _line('Thời điểm thanh toán', _vnAt(item.paidAt, fullDate: true)),
            if (paymentRef != null && paymentRef.isNotEmpty)
              _line('Mã giao dịch', paymentRef, selectable: true),
          ]),
          if (refund != null || item.refunded || reversed)
            _section('Hoàn tiền', [
              _line(
                'Trạng thái',
                refund?.simulated == true ? 'Đã ghi nhận hoàn tiền mô phỏng' : refundDone ? 'Đã hoàn cho bệnh nhân' : 'Đang xử lý',
              ),
              if (refund != null)
                _line(
                  refundDone ? 'Số tiền đã hoàn' : 'Số tiền chờ hoàn',
                  vnd(item.amountPaidVnd),
                ),
              if (refund != null && !refund.simulated && refund.destination.isNotEmpty)
                _line('Hoàn về', gatewayLabel(refund.destination)),
              if (refundedAt != null)
                _line('Thời điểm hoàn', _vnAt(refundedAt, fullDate: true)),
              if (reason != null)
                _line(
                  'Lý do',
                  reason == 'CANCELLED_BY_PATIENT'
                      ? 'Bệnh nhân đã hủy yêu cầu.'
                      : refundReasonText(reason),
                ),
              if (complaint != null && complaint.isNotEmpty)
                _line('Mã khiếu nại', complaint, selectable: true),
              if (reversed)
                Text(
                  'Khoản điều chỉnh được ghi vào tháng hoàn tiền.',
                  style: serif(13, color: T.n700),
                ),
            ]),
          if (payoutId != null || payoutAt != null)
            _section(
              'Chuyển khoản',
              [
                if (payoutAt != null)
                  _line('Đã chuyển lúc', _vnAt(payoutAt, fullDate: true)),
              ],
              action: payoutId == null
                  ? null
                  : PharmLinkRow(
                      icon: PhosphorIconsRegular.bank,
                      title: 'Xem kỳ chuyển khoản',
                      onTap: () => go(context, 'p33', payoutId),
                    ),
            ),
          if (invoice != null || (invoiceRef != null && invoiceRef.isNotEmpty))
            _section(
              'Hóa đơn',
              [
                if (invoiceRef != null && invoiceRef.isNotEmpty)
                  _line('Số hóa đơn', invoiceRef, selectable: true),
              ],
              action: invoice == null
                  ? null
                  : PharmLinkRow(
                      icon: PhosphorIconsRegular.receipt,
                      title: 'Xem hóa đơn PDF',
                      onTap: () => _invoice(invoice),
                    ),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => PScreen(
    bg: T.shell,
    top: PharmTopBar(
      kicker: '',
      title: 'Chi tiết thu nhập',
      back: true,
      onBack: () => back(context),
    ),
    body: FutureBuilder<HistoryDetail?>(
      future: _data,
      builder: (context, snap) {
        if (_paymentId != null &&
            !snap.hasData &&
            (snap.hasError || PageConnection.of(context)?.offline == true)) {
          return ConnectionRetry(
            message: 'Chưa tải được thu nhập của phiên tư vấn.',
            onRetry: () => setState(() => _data = _api.item(_paymentId!)),
          );
        }
        if (snap.connectionState != ConnectionState.done) {
          return const Center(
            child: CircularProgressIndicator(color: T.primary),
          );
        }
        final detail = snap.data;
        if (detail == null) {
          return const Panel.neutral('Không tìm thấy phiên này.');
        }
        return _body(detail);
      },
    ),
  );
}
