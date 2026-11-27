// DFOI-310 · S54 lịch sử tư vấn & thanh toán, S58 biên nhận một phiên (bệnh nhân). Dữ liệu: 084.
import 'package:flutter/material.dart';
import '../../core/network/page_connection.dart';
import '../../core/ui/paged_list.dart';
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
String _at(DateTime d) => _when.format(_vnTime(d));
DateTime _vnTime(DateTime d) => d.toUtc().add(const Duration(hours: 7));
final _day = DateFormat('dd/MM/yyyy');
final _clock = DateFormat('HH:mm');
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
    final month = _month;
    final filter = _filter;
    final cursor = more ? _next : null;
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
      final page = await _api.list(
        'PATIENT',
        filter: filter,
        month: month,
        before: cursor,
      );
      final totals = more ? _totals : await _api.totals('PATIENT', month);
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

  Widget _stat(String label, int? value) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: serif(13, color: T.n700)),
          const SizedBox(height: 4),
          Text(value == null ? '—' : vnd(value), style: serif(21, weight: FontWeight.w700), softWrap: true),
        ],
      );

  @override
  Widget build(BuildContext context) {
    final last = _month == _thisMonth;
    return Screen.slivers(
      backdropTint: T.infoTint,
      onRefresh: _load,
      masthead: const Masthead(
        kicker: '',
        title: 'Lịch sử thanh toán',
        back: true,
      ),
      slivers: [
        SliverToBoxAdapter(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ClinicalSpotlight(
                tint: T.infoTint,
                padding: const EdgeInsets.fromLTRB(12, 6, 12, 16),
                child: Column(
                  children: [
                    Row(
                      children: [
                        IconButton(
                          tooltip: 'Tháng trước',
                          onPressed: () => _shift(-1),
                          icon: const Icon(
                            PhosphorIconsRegular.caretLeft,
                            size: 18,
                          ),
                        ),
                        Expanded(
                          child: Text(
                            'Tháng ${DateFormat('MM/yyyy').format(_month)}',
                            textAlign: TextAlign.center,
                            style: serif(15, weight: FontWeight.w600),
                          ),
                        ),
                        IconButton(
                          tooltip: 'Tháng sau',
                          onPressed: last ? null : () => _shift(1),
                          icon: const Icon(
                            PhosphorIconsRegular.caretRight,
                            size: 18,
                          ),
                        ),
                      ],
                    ),
                    const Divider(height: 12, color: T.n200),
                    Row(
                      children: [
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 4),
                            child: Wrap(
                              spacing: 20,
                              runSpacing: 10,
                              children: [
                                _stat('Đã chi', _totals?.spentVnd),
                                _stat('Đã hoàn', _totals?.refundedVnd),
                              ],
                            ),
                          ),
                        ),
                        const ClinicalIllustration(
                          ClinicalArt.receipt,
                          size: 64,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  for (final (f, label) in const [
                    ('ALL', 'Tất cả'),
                    ('COMPLETED', 'Hoàn thành'),
                    ('REFUNDED', 'Hoàn tiền'),
                  ])
                    Chip2(
                      label,
                      selected: _filter == f,
                      onTap: () {
                        if (f == _filter) return;
                        _filter = f;
                        _load(reset: true);
                      },
                    ),
                ],
              ),
              if (_loading && !_loadingMore)
                const Padding(
                  padding: EdgeInsets.only(top: 12),
                  child: LinearProgressIndicator(),
                ),
              if (_failed)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: ConnectionRetry(
                    message: 'Chưa tải được lịch sử.',
                    onRetry: _load,
                  ),
                ),
              if (!_loading && !_failed && _items.isEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 24),
                  child: Text(
                    'Chưa có phiên tư vấn nào trong tháng này.',
                    style: serif(14, color: T.n700),
                  ),
                ),
            ],
          ),
        ),
        if (_items.isNotEmpty)
          PagedSliverList(
            itemCount: _items.length,
            itemBuilder: (_, index) {
              final item = _items[index];
              final day = _day.format(_vnTime(item.paidAt));
              final firstOfDay =
                  index == 0 ||
                  day != _day.format(_vnTime(_items[index - 1].paidAt));
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (firstOfDay) SectionLabel(day),
                  ShellCard(
                    padding: EdgeInsets.zero,
                    child: _HistoryCard(
                      item,
                      onTap: item.planCall
                          ? null
                          : () => go(context, 's58', item.paymentId),
                    ),
                  ),
                  const SizedBox(height: 4),
                ],
              );
            },
            footer: _failed || (_loading && !_loadingMore)
                ? null
                : PageContinuation(
                    key: ValueKey((_month, _filter)),
                    hasMore: _next != null,
                    loading: _loadingMore,
                    error: _moreError,
                    onLoad: () => _load(more: true),
                  ),
          ),
      ],
    );
  }
}

class _HistoryCard extends StatelessWidget {
  final HistoryItem i;
  final VoidCallback? onTap;
  const _HistoryCard(this.i, {required this.onTap});

  @override
  Widget build(BuildContext context) {
    final meta = serif(13, color: T.n700);
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(T.cardRadius),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            ExcludeSemantics(
              child: ClinicalGlyph(
                i.planCall ? PhosphorIconsRegular.phone : PhosphorIconsRegular.receipt,
                size: 36,
                tint: T.infoTint,
                ink: T.infoInk,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text(i.counterpartName.trim().isEmpty ? 'Tư vấn dược sĩ' : i.counterpartName,
                    style: serif(15, weight: FontWeight.w600)),
                const SizedBox(height: 3),
                Text('${i.planCall ? 'Giờ tư vấn' : 'Giờ thanh toán'} ${_clock.format(_vnTime(i.paidAt))}', style: meta),
                if (i.planCall) ...[
                  if (i.channels.isNotEmpty) Text(i.channels.map(channelLabel).join(', '), style: meta),
                  if (i.durationSeconds != null) Text(_minutes(i.durationSeconds!), style: meta),
                ],
                const SizedBox(height: 8),
                OverflowBar(
                  alignment: MainAxisAlignment.spaceBetween,
                  overflowAlignment: OverflowBarAlignment.start,
                  spacing: 8,
                  overflowSpacing: 6,
                  children: [
                    Tag(i.patientChip, bg: i.refunded ? T.greenTint : T.ground,
                        fg: i.refunded ? T.greenHover : T.n700),
                    if (i.planCall)
                      Text(i.planLabel, key: ValueKey('history-plan-${i.sessionId}'),
                          style: serif(14, weight: FontWeight.w600, color: T.green))
                    else
                      Text(vnd(i.feeVnd), style: serif(15,
                          weight: FontWeight.w700, decoration: i.struck ? TextDecoration.lineThrough : null)),
                  ],
                ),
              ]),
            ),
            if (onTap != null) ...[
              const SizedBox(width: 6),
              const Icon(PhosphorIconsRegular.caretRight, size: 16, color: T.n600),
            ],
          ]),
        ),
      ),
    );
  }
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
      ClinicalSpotlight(
        tint: T.infoTint,
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Thực trả', style: serif(13, color: T.n700)),
              const SizedBox(height: 4),
              Text(vnd(d.finalPaidVnd), style: serif(26, weight: FontWeight.w700)),
              const SizedBox(height: 8),
              Tag(moneyStatusLabel(i.money), bg: i.refunded ? T.greenTint : T.shell,
                  fg: i.refunded ? T.greenHover : T.n800),
            ]),
          ),
          const SizedBox(width: 10),
          const ClinicalIllustration(ClinicalArt.receipt, size: 72),
        ]),
      ),
      const SectionLabel('Thông tin tư vấn'),
      ShellCard(child: Column(children: [
        _row('Dược sĩ', i.counterpartName),
        if (i.startedAt != null) _row('Bắt đầu', _at(i.startedAt!)),
        if (i.durationSeconds != null) _row('Thời lượng phiên', _minutes(i.durationSeconds!)),
        if (i.sessionId != null) _CallTotals(i.sessionId!, row: _row),
        if (i.channels.isNotEmpty) _row('Hình thức', i.channels.map(channelLabel).join(', ')),
      ])),
      const SectionLabel('Thanh toán'),
      ShellCard(child: Column(children: [
        _row('Phí tư vấn', vnd(i.feeVnd)),
        if (i.amountPaidVnd != i.feeVnd) _row('Đã thanh toán', vnd(i.amountPaidVnd)),
        _row('Phương thức', gatewayLabel(i.gateway)),
        if (d.paidRef case final ref? when ref.isNotEmpty) _row('Mã giao dịch', ref),
        _row('Thời điểm', _at(i.paidAt)),
      ])),
      if (r != null) ...[
        SectionLabel(r.done ? 'Đã hoàn tiền' : 'Đang hoàn tiền'),
        ShellCard(child: Column(children: [
          _row('Số tiền', vnd(i.amountPaidVnd)),
          _row('Hoàn về', gatewayLabel(r.destination)),
          if (r.at != null) _row('Thời điểm', _at(r.at!)),
          _row('Lý do', r.reason == 'COMPLAINT'
              ? 'Khiếu nại ${r.complaintReference ?? ''}'.trim()
              : refundReasonText(r.reason)),
        ])),
      ],
      const SizedBox(height: 16),
      if (d.invoice != null) SecondaryButton('Xem hoá đơn (PDF)', onTap: () => _invoice(d.invoice!)),
      if (d.canRate) ...[
        const SizedBox(height: 8),
        PrimaryButton('Đánh giá dược sĩ', onTap: () => go(context, 's35', i.sessionId)),
      ],
      if (i.sessionStatus == 'COMPLETED' && i.money == MoneyStatus.settled)
        GhostButton('Báo cáo sự cố', onTap: () => go(context, 's42', i.sessionId)),
      if (i.counterpartId != null)
        GhostButton('Đặt lại', onTap: () => go(context, 's55', BookingPharmacist(i.counterpartId!, i.counterpartName, avatarUrl: i.avatarUrl))),
    ]);
  }

  @override
  Widget build(BuildContext context) => Screen(
        backdropTint: T.infoTint,
        masthead: const Masthead(kicker: '', title: 'Biên nhận', back: true),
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
          return Column(children: [
            row('Thời gian gọi', formatCallDuration(log.totalConnectedSeconds)),
            row('Số cuộc gọi', '${log.count}'),
          ]);
        },
      );
  }
}
