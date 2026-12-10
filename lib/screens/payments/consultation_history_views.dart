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
import '../../features/subscription/subscription_api.dart' show SubscriptionApi, SubscriptionPayment, vnd;
import '../../features/subscription/subscription_screens.dart' show SubscriptionPaymentTile;
import '../../prototype/design.dart';
import '../consultation/booking_views.dart' show BookingPharmacist;

final _when = DateFormat('dd/MM/yyyy HH:mm');
String _at(DateTime d) => _when.format(_vnTime(d));
DateTime _vnTime(DateTime d) => d.toUtc().add(const Duration(hours: 7));
final _day = DateFormat('dd/MM/yyyy');
final _clock = DateFormat('HH:mm');
String _minutes(int seconds) => '${(seconds / 60).ceil()} phút';

/// S54 · Lịch sử thanh toán: tab "Tư vấn" (phiên tư vấn, 084) và tab "Gói cước" (thanh toán gói,
/// trước đây nằm cuối S39). Route arg `'subscription'` mở thẳng tab Gói cước.
class S54ConsultationHistory extends StatefulWidget {
  /// Chỉ test truyền vào.
  final HistoryApi? api;
  final SubscriptionApi? subscriptionApi;
  final DateTime Function()? now;
  final bool subscriptionTab;
  const S54ConsultationHistory({super.key, this.api, this.subscriptionApi, this.now, this.subscriptionTab = false});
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

  /// 0 = Tư vấn, 1 = Gói cước.
  late int _tab = widget.subscriptionTab ? 1 : 0;
  bool _argRead = false;

  // Tab Gói cước: thanh toán gói theo tháng (giờ VN), lọc trạng thái ngay trên máy.
  late final SubscriptionApi _plans = widget.subscriptionApi ?? SubscriptionApi();
  late DateTime _planMonth = _thisMonth;
  String _planFilter = 'ALL';
  Map<String, String>? _planNames;
  List<SubscriptionPayment>? _planPayments;
  bool _planLoading = false;
  bool _planFailed = false;
  int _planRequest = 0;

  @override
  void initState() {
    super.initState();
    _load();
    if (_tab == 1) _loadPlans();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_argRead) return;
    _argRead = true;
    if (ModalRoute.of(context)?.settings.arguments == 'subscription' && _tab != 1) {
      _tab = 1;
      _loadPlans();
    }
  }

  void _openTab(int tab) {
    if (tab == _tab) return;
    setState(() => _tab = tab);
    if (tab == 1 && _planPayments == null && !_planLoading) _loadPlans();
  }

  Future<void> _loadPlans() async {
    final request = ++_planRequest;
    final month = _planMonth;
    setState(() {
      _planLoading = true;
      _planFailed = false;
    });
    try {
      final names = _planNames ?? {for (final p in await _plans.packages()) p.code: p.name};
      final payments = await _plans.payments(month: month);
      if (!mounted || request != _planRequest) return;
      setState(() {
        _planNames = names;
        _planPayments = payments;
        _planLoading = false;
      });
    } catch (_) {
      if (!mounted || request != _planRequest) return;
      setState(() {
        _planLoading = false;
        _planFailed = true;
      });
    }
  }

  void _shiftPlans(int months) {
    _planMonth = DateTime(_planMonth.year, _planMonth.month + months);
    _planPayments = null;
    _loadPlans();
  }

  static bool _planMatches(String filter, SubscriptionPayment p) => switch (filter) {
        'PAID' => p.status == 'PAID',
        'FAILED' => p.status == 'FAILED' || p.status == 'CANCELLED',
        _ => true,
      };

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

  Widget _stat(String label, int? value) => _statText(label, value == null ? null : vnd(value));

  Widget _statText(String label, String? value) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: serif(13, color: T.n700)),
          const SizedBox(height: 4),
          Text(value ?? '—', style: serif(21, weight: FontWeight.w700), softWrap: true),
        ],
      );

  /// Thẻ tháng dùng chung cho hai tab: lùi/tiến tháng, rồi các số tổng.
  Widget _monthCard({required DateTime month, required void Function(int) onShift, required List<Widget> stats}) =>
      ClinicalSpotlight(
        tint: T.infoTint,
        padding: const EdgeInsets.fromLTRB(12, 6, 12, 16),
        child: Column(
          children: [
            Row(
              children: [
                IconButton(
                  tooltip: 'Tháng trước',
                  onPressed: () => onShift(-1),
                  icon: const Icon(
                    PhosphorIconsRegular.caretLeft,
                    size: 18,
                  ),
                ),
                Expanded(
                  child: Text(
                    'Tháng ${DateFormat('MM/yyyy').format(month)}',
                    textAlign: TextAlign.center,
                    style: serif(15, weight: FontWeight.w600),
                  ),
                ),
                IconButton(
                  tooltip: 'Tháng sau',
                  onPressed: month == _thisMonth ? null : () => onShift(1),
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
                    child: Wrap(spacing: 20, runSpacing: 10, children: stats),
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
      );

  Widget _chips(List<(String, String)> options, String selected, void Function(String) onSelect) => Wrap(
        spacing: 8,
        runSpacing: 6,
        children: [
          for (final (f, label) in options)
            Chip2(
              label,
              selected: selected == f,
              onTap: () {
                if (f != selected) onSelect(f);
              },
            ),
        ],
      );

  List<Widget> _planSlivers() {
    final all = _planPayments;
    final shown = [for (final p in all ?? const <SubscriptionPayment>[]) if (_planMatches(_planFilter, p)) p];
    final spent = all?.where((p) => p.status == 'PAID').fold<int>(0, (sum, p) => sum + p.amount);
    return [
      SliverToBoxAdapter(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _monthCard(month: _planMonth, onShift: _shiftPlans, stats: [
              _stat('Đã chi', spent),
              _statText('Giao dịch', all == null ? null : '${all.length}'),
            ]),
            const SizedBox(height: 14),
            _chips(const [('ALL', 'Tất cả'), ('PAID', 'Thành công'), ('FAILED', 'Không thành công')], _planFilter,
                (f) => setState(() => _planFilter = f)),
            if (_planLoading)
              const Padding(
                padding: EdgeInsets.only(top: 12),
                child: LinearProgressIndicator(),
              ),
            if (_planFailed)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: ConnectionRetry(
                  message: 'Chưa tải được lịch sử gói cước.',
                  onRetry: _loadPlans,
                ),
              ),
            if (!_planLoading && !_planFailed && all != null && shown.isEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 24),
                child: Text(
                  all.isEmpty ? 'Chưa có giao dịch gói cước nào trong tháng này.' : 'Không có giao dịch phù hợp.',
                  style: serif(14, color: T.n700),
                ),
              ),
          ],
        ),
      ),
      if (shown.isNotEmpty)
        SliverList.builder(
          itemCount: shown.length,
          itemBuilder: (_, index) {
            final pay = shown[index];
            final day = _day.format(_vnTime(pay.createdAt));
            final firstOfDay = index == 0 || day != _day.format(_vnTime(shown[index - 1].createdAt));
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (firstOfDay) SectionLabel(day),
                ShellCard(
                  padding: EdgeInsets.zero,
                  child: SubscriptionPaymentTile(pay, planName: _planNames?[pay.package] ?? pay.package),
                ),
                const SizedBox(height: 4),
              ],
            );
          },
        ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    return Screen.slivers(
      backdropTint: T.infoTint,
      onRefresh: () => _tab == 0 ? _load() : _loadPlans(),
      masthead: const Masthead(
        kicker: '',
        title: 'Lịch sử thanh toán',
        back: true,
      ),
      slivers: [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: Segmented(const ['Tư vấn', 'Gói cước'], selected: _tab, onTap: _openTab),
          ),
        ),
        if (_tab == 1) ..._planSlivers() else ..._consultationSlivers(),
      ],
    );
  }

  List<Widget> _consultationSlivers() => [
        SliverToBoxAdapter(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _monthCard(month: _month, onShift: _shift, stats: [
                _stat('Đã chi', _totals?.spentVnd),
                _stat('Đã hoàn', _totals?.refundedVnd),
              ]),
              const SizedBox(height: 14),
              _chips(const [('ALL', 'Tất cả'), ('COMPLETED', 'Hoàn thành'), ('REFUNDED', 'Hoàn tiền')], _filter, (f) {
                _filter = f;
                _load(reset: true);
              }),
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
      ];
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
        SectionLabel(r.simulated ? 'Hoàn tiền mô phỏng' : r.done ? 'Đã hoàn tiền' : 'Đang hoàn tiền'),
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
