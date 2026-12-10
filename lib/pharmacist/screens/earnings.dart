// Group H — Earnings & payout (UC 77/78 · 89/90, DFOI-309).
// Thu nhập từ sổ giao dịch. Kỳ chi trả được lập từ ngày 05 và chuyển sau khi duyệt (101).
import 'package:flutter/material.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';
import '../../core/network/page_connection.dart';
import '../data/earnings_repo.dart';
import '../design.dart';
import '../tab_shell.dart';

String _two(int n) => n.toString().padLeft(2, '0');
String _ddmm(DateTime d) => '${_two(d.day)}/${_two(d.month)}';
String _period(DateTime p) => '${_two(p.month)}/${p.year}';
String _pct(double r) => '${(r * 100).round()}%';
String _signed(int v) => v < 0 ? '−${vnd(-v)}' : vnd(v);

Widget _loading() => const Padding(
    padding: EdgeInsets.only(top: 40), child: Center(child: CircularProgressIndicator(color: T.primary)));

Widget _failed(VoidCallback retry) => ConnectionRetry(
  message: 'Chưa tải được dữ liệu thu nhập.', onRetry: retry,
);

String earningKind(String kind) =>
    switch (kind) {
      'REVERSAL' => 'Hoàn tiền khiếu nại',
      'ADJUSTMENT' => 'Điều chỉnh',
      'PLAN_CALL' => 'Cuộc gọi theo gói',
      'KPI_BONUS' => 'Thưởng KPI',
      _ => 'Phiên tư vấn',
    };

String payoutStatusText(Payout p) => switch (p.status) {
      'PAID' when p.gatewayRef?.startsWith('SBPO-') == true => 'Đã ghi nhận chi trả mô phỏng',
      'PAID' => p.paidAt == null ? 'Đã chuyển' : 'Đã chuyển ${_ddmm(p.paidAt!.toLocal())}',
      'FAILED' => 'Lỗi — ${p.failureReason ?? 'không rõ'}${p.attempts < 3 ? ' · sẽ thử lại' : ' · Admin đang xử lý'}',
      'PENDING_APPROVAL' => 'Chờ duyệt',
      _ => 'Đang chuyển',
    };

Widget _statusPill(Payout p) => switch (p.status) {
      'PAID' when p.gatewayRef?.startsWith('SBPO-') == true => const Pill.neutral('Mô phỏng'),
      'PAID' => const Pill('Đã chuyển', bg: T.greenTint, fg: T.greenDeep),
      'FAILED' => const Pill.alert('Lỗi'),
      'PENDING_APPROVAL' => const Pill.neutral('Chờ duyệt'),
      _ => const Pill.neutral('Đang chuyển'),
    };

/// 29 · Thu nhập — tab **Thu nhập** (UC 77/78).
class P29Earnings extends StatefulWidget {
  /// Chỉ test truyền vào.
  final Future<EarningsSnapshot> Function()? load;
  final DateTime Function()? now;
  const P29Earnings({super.key, this.load, this.now});
  @override
  State<P29Earnings> createState() => _P29EarningsState();
}

class _P29EarningsState extends State<P29Earnings> with PharmacistTabRefresh<P29Earnings> {
  late Future<EarningsSnapshot> _data = _load();
  EarningsSnapshot? _fresh; // lần đọc nền gần nhất; thắng dữ liệu của _data
  static const _initialEntries = 4;
  int _visibleEntries = _initialEntries;
  Future<EarningsSnapshot> _load() => widget.load?.call() ?? EarningsRepo.snapshot();

  @override
  Future<void> refreshTab() async {
    try {
      final d = await _load();
      if (mounted) setState(() => _fresh = d);
    } catch (_) {
      // Giữ màn đang có khi kiểm tra nền lỗi.
    }
  }

  @override
  Widget build(BuildContext context) => PScreen(
        bg: T.shell,
        bottom: const PharmTabBar(active: 'p29'),
        onRefresh: refreshPage,
        top: const PharmTopBar(kicker: 'Earnings', title: 'Thu nhập'),
        body: FutureBuilder(
          future: _data,
          builder: (context, snap) {
            final d = _fresh ?? snap.data;
            if (d != null) return _body(d);
            return snap.hasError || PageConnection.of(context)?.offline == true
                ? _failed(() => setState(() => _data = _load())) : _loading();
          },
        ),
      );

  Widget _body(EarningsSnapshot d) {
    final today = vnDay((widget.now ?? DateTime.now)());
    final month = DateTime(today.year, today.month);
    final mine = d.earnings.where((e) => e.earnedMonth == month).toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    final total = mine.fold(0, (sum, entry) => sum + entry.amountVnd);
    return PharmTabContent(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ShellCard(
            color: T.tint,
            radius: 16,
            padding: const EdgeInsets.all(20),
            child: PharmIllustratedContent(
              art: ClinicalArt.pharmacistEarnings,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Thu nhập tư vấn · Tháng ${_period(month)}',
                      style: serif(14, color: T.greenDeep, weight: FontWeight.w600)),
                  const SizedBox(height: 6),
                  money(_signed(total), size: 34, w: FontWeight.w700),
                  const SizedBox(height: 4),
                  Text('Trước phí nền tảng', style: serif(13, color: T.n700)),
                ],
              ),
            ),
          ),
          const SizedBox(height: 4),
          PharmLinkRow(
            icon: PhosphorIconsRegular.receipt,
            title: 'Lịch sử từng phiên',
            onTap: () => go(context, 'p28'),
          ),
          const Divider(height: 1, color: T.n200),
          PharmLinkRow(
            icon: PhosphorIconsRegular.shoppingBag,
            title: 'Lịch sử đơn thuốc',
            onTap: () => go(context, 'p52'),
          ),
          const Divider(height: 1, color: T.n200),
          const SizedBox(height: 20),
          _transfers(d, today),
          const SizedBox(height: 20),
          _activity(mine, month),
        ],
      ),
    );
  }

  Widget _transfers(EarningsSnapshot data, DateTime today) {
    final pending = nextTransfer(data.earnings, data.rate, today);
    final last = data.payouts.firstOrNull;
    final bank = data.bankLast4;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionHead('Chi trả'),
        ShellCard(
          color: T.ground,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (pending.net > 0) ...[
                      Text('Ước tính sau phí', style: serif(13, color: T.n700)),
                      const SizedBox(height: 4),
                      money(vnd(pending.net), size: 23, w: FontWeight.w700),
                      const SizedBox(height: 4),
                      Text(
                        '${vnd(pending.gross)} − ${vnd(pending.commission)} phí nền tảng trên tiền phiên',
                        style: serif(13, color: T.n700, height: 1.4),
                      ),
                    ] else
                      Text('Chưa có khoản đến kỳ chuyển.',
                          style: serif(14, weight: FontWeight.w600)),
                    const SizedBox(height: 6),
                    Text(
                      pending.net > 0 && bank != null
                          ? 'Dự kiến lập kỳ ngày ${_ddmm(pending.date)}. Chuyển khoản sau khi duyệt.'
                          : 'Khoản chi trả được chuyển sau khi kỳ được duyệt.',
                      style: serif(13, color: T.n700, height: 1.4),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1, color: T.n200),
              PharmLinkRow(
                key: const ValueKey('p29-bank'),
                icon: PhosphorIconsRegular.bank,
                title: 'Tài khoản nhận tiền',
                subtitle: bank == null
                    ? 'Chưa xác minh. Thu nhập được giữ tới khi có tài khoản xác minh.'
                    : 'Đã xác minh · •••• $bank',
                onTap: () => go(context, 'p32'),
              ),
              const Divider(height: 1, color: T.n200),
              PharmLinkRow(
                icon: PhosphorIconsRegular.clockCounterClockwise,
                title: 'Lịch sử chuyển khoản',
                subtitle: last == null
                    ? null
                    : 'Tháng ${_period(last.period)} · ${last.status == 'FAILED' ? 'Chuyển chưa thành công' : payoutStatusText(last)}',
                onTap: () => go(context, 'p30'),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _activity(List<Earning> entries, DateTime month) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      SectionHead('Ghi nhận tháng ${_period(month)}'),
      if (entries.isEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Text('Chưa có khoản thu nhập nào trong tháng này.',
              style: serif(14, color: T.n700, height: 1.4)),
        ),
      for (final entry in entries.take(_visibleEntries)) ...[
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Row(
            children: [
              Expanded(
                flex: 3,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(earningKind(entry.kind),
                        style: serif(14, weight: FontWeight.w600)),
                    const SizedBox(height: 3),
                    Text(_ddmm(vnDay(entry.createdAt)),
                        style: serif(13, color: T.n700)),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Flexible(
                flex: 2,
                child: Align(
                  alignment: Alignment.centerRight,
                  child: Text(
                    _signed(entry.amountVnd),
                    textAlign: TextAlign.end,
                    style: serif(15, weight: FontWeight.w600,
                        color: entry.amountVnd < 0 ? T.redDeep : T.ink),
                  ),
                ),
              ),
            ],
          ),
        ),
        const Divider(height: 1, color: T.n200),
      ],
      if (entries.length > _visibleEntries)
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: TextButton(
            onPressed: () => setState(() => _visibleEntries += 12),
            child: const Text('Xem thêm ghi nhận'),
          ),
        ),
    ],
  );
}

/// 30 · Lịch sử chuyển khoản (UC 89/90).
class P30PayoutHistory extends StatefulWidget {
  /// Chỉ test truyền vào.
  final Future<List<Payout>> Function()? load;
  const P30PayoutHistory({super.key, this.load});
  @override
  State<P30PayoutHistory> createState() => _P30PayoutHistoryState();
}

class _P30PayoutHistoryState extends State<P30PayoutHistory> {
  late final _fetch = widget.load ?? EarningsRepo.payouts;
  late Future<List<Payout>> _data = _fetch();

  Widget _row(BuildContext context, Payout p) => GestureDetector(
        onTap: () => go(context, 'p33', p.id),
        behavior: HitTestBehavior.opaque,
        child: Container(
          margin: const EdgeInsets.only(bottom: 10),
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(color: T.shell, borderRadius: BorderRadius.circular(20)),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Text('Tháng ${_period(p.period)}', style: serif(16, weight: FontWeight.w600)),
                  const SizedBox(width: 8),
                  _statusPill(p),
                ]),
                const SizedBox(height: 3),
                Text('${vnd(p.grossVnd)} − ${_pct(p.commissionRate)} ${vnd(p.commissionVnd)}', style: serif(14, color: T.n700)),
                Text(payoutStatusText(p),
                    style: serif(14, color: p.status == 'FAILED' ? T.redDeep : T.n700)),
                if (p.gatewayRef != null) Text('${p.gatewayRef!.startsWith('SBPO-') ? 'Mã chi trả mô phỏng' : 'Mã'} ${p.gatewayRef}', style: serif(13, color: T.n600)),
              ]),
            ),
            const SizedBox(width: 10),
            money(vnd(p.netVnd), size: 16, w: FontWeight.w700, color: p.status == 'FAILED' ? T.red : T.ink),
          ]),
        ),
      );

  @override
  Widget build(BuildContext context) => PScreen(
        top: PharmTopBar(
            kicker: 'Payout history', title: 'Lịch sử chuyển khoản', back: true, onBack: () => back(context)),
        body: FutureBuilder(
          future: _data,
          builder: (context, snap) {
            if (snap.hasError || (!snap.hasData && PageConnection.of(context)?.offline == true)) {
              return _failed(() => setState(() => _data = _fetch()));
            }
            if (!snap.hasData) return _loading();
            if (snap.data!.isEmpty) {
              return Padding(
                  padding: const EdgeInsets.only(top: 24),
                  child: Text('Chưa có kỳ chuyển khoản nào.', style: serif(14, color: T.n700)));
            }
            return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              for (final p in snap.data!) _row(context, p),
            ]);
          },
        ),
        footer: footnote('Hệ thống tự chuyển khoản từ ngày 05 hằng tháng. Chuyển lỗi thì thử lại sau 1 ngày, tối đa 3 lần, '
            'sau đó Admin xử lý.'),
      );
}

/// 33 · Một kỳ chuyển khoản và đúng các dòng nó đã trả. Route arg: id kỳ (String).
class P33PayoutPeriod extends StatefulWidget {
  /// Chỉ test truyền vào.
  final Future<(Payout, List<Earning>)> Function(String id)? load;
  const P33PayoutPeriod({super.key, this.load});
  @override
  State<P33PayoutPeriod> createState() => _P33PayoutPeriodState();
}

class _P33PayoutPeriodState extends State<P33PayoutPeriod> {
  Future<(Payout, List<Earning>)>? _data;
  String? _id;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final arg = ModalRoute.of(context)?.settings.arguments;
    if (_id == null && arg is String) {
      _id = arg;
      _data = (widget.load ?? EarningsRepo.payoutDetail)(arg);
    }
  }

  @override
  Widget build(BuildContext context) => PScreen(
        top: PharmTopBar(kicker: 'Payout', title: 'Chi tiết kỳ', back: true, onBack: () => back(context)),
        body: _data == null
            ? Text('Không tìm thấy kỳ chuyển khoản.', style: serif(14, color: T.n700))
            : FutureBuilder(
                future: _data,
                builder: (context, snap) {
                  if (snap.hasError || (!snap.hasData && PageConnection.of(context)?.offline == true)) {
                    return _failed(() => setState(() => _data = (widget.load ?? EarningsRepo.payoutDetail)(_id!)));
                  }
                  if (!snap.hasData) return _loading();
                  final (p, rows) = snap.data!;
                  final sum = rows.fold(0, (a, e) => a + e.amountVnd);
                  return gap(12, [
                    Row(children: [
                      Text('Tháng ${_period(p.period)}', style: serif(17, weight: FontWeight.w600)),
                      const SizedBox(width: 8),
                      _statusPill(p),
                    ]),
                    Text(payoutStatusText(p), style: serif(12.5, color: T.n700)),
                    Column(children: [
                      for (final e in rows)
                        KV('${earningKind(e.kind)} · ${_ddmm(e.createdAt.toLocal())}',
                            money(_signed(e.amountVnd), color: e.amountVnd < 0 ? T.red : T.ink)),
                      KV.total('Tổng', money(vnd(sum), w: FontWeight.w600)),
                      KV('Phí nền tảng ${_pct(p.commissionRate)}', money('−${vnd(p.commissionVnd)}')),
                      KV.total('Thực nhận', money(vnd(p.netVnd), color: T.primary, size: 16, w: FontWeight.w600)),
                    ]),
                    if (p.bankLast4 != null) Text('Vào tài khoản •••• ${p.bankLast4}', style: serif(12, color: T.n600)),
                  ]);
                },
              ),
      );
}
