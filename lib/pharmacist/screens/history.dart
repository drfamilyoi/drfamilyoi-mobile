// DFOI-310 · Lịch sử từng phiên của dược sĩ (P28) và thu nhập một phiên (P52), đọc qua RPC của 084.
// Phí nền tảng / thực nhận của một phiên lấy nguyên từ hoá đơn (BR-new-18).
import 'package:flutter/material.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';

import '../../core/network/page_connection.dart';
import '../../core/ui/paged_list.dart';
import '../../features/payments/consultation_history_api.dart';
import '../../features/payments/invoice_pdf.dart';
import '../../features/profile/profile_service.dart' show initials;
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
    return Material(
      key: ValueKey('earning-${item.paymentId}'),
      color: T.shell,
      child: InkWell(
        onTap: () => go(context, 'p52', item.paymentId),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 4),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ExcludeSemantics(
                child: Avatar(
                  initials(item.counterpartName),
                  size: 38,
                  url: item.avatarUrl,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          flex: 3,
                          child: Text(
                            item.counterpartName.isEmpty
                                ? 'Phiên tư vấn'
                                : item.counterpartName,
                            style: serif(
                              15,
                              weight: FontWeight.w700,
                              height: 1.35,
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
                              style: serif(
                                14,
                                weight: FontWeight.w700,
                                color: amountColor,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Wrap(
                      spacing: 8,
                      runSpacing: 2,
                      children: [
                        Text(
                          _vnAt(item.paidAt),
                          style: serif(12, color: T.n700),
                        ),
                        if (item.channels.isNotEmpty)
                          Text(
                            item.channels.map(channelLabel).join(', '),
                            style: serif(12, color: T.n700),
                          ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: _pill(item),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              const ExcludeSemantics(
                child: Icon(
                  PhosphorIconsRegular.caretRight,
                  size: 16,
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

  @override
  Widget build(BuildContext context) => PScreen(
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
            ],
          ),
        ),
      ),
      if (_items.isNotEmpty)
        PagedSliverList(
          itemCount: _items.length,
          itemBuilder: (_, index) => PharmTabContent(
            child: Column(
              children: [
                _row(_items[index]),
                const Divider(height: 1, color: T.n200),
              ],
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
        top: PharmTopBar(kicker: 'Earning', title: 'Thu nhập phiên', back: true, onBack: () => back(context)),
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
