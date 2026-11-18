// Group H — Earnings & payout (UC 77/78 · 89/90, DFOI-309).
// Mỗi phiên tư vấn đã chốt là một dòng thu nhập bằng giá bệnh nhân trả (082). Từ ngày 05 hằng tháng hệ
// thống tự chuyển khoản mọi dòng chưa trả của các tháng trước, sau phí nền tảng (083). Không ví, không rút
// tiền, Admin không bấm tay. Mọi tổng là tổng các dòng.
import 'package:flutter/material.dart';
import '../../core/network/page_connection.dart';
import '../data/earnings_repo.dart';
import '../design.dart';
import '../tab_shell.dart';
import '../../features/notifications/inbox_view.dart' show NotificationBell;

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
      'PAID' => p.paidAt == null ? 'Đã chuyển' : 'Đã chuyển ${_ddmm(p.paidAt!.toLocal())}',
      'FAILED' => 'Lỗi — ${p.failureReason ?? 'không rõ'}${p.attempts < 3 ? ' · sẽ thử lại' : ' · Admin đang xử lý'}',
      'PENDING_APPROVAL' => 'Chờ duyệt',
      _ => 'Đang chuyển',
    };

Widget _statusPill(Payout p) => switch (p.status) {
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
        bottom: const PharmTabBar(active: 'p29'),
        onRefresh: refreshPage,
        top: PharmTopBar(kicker: 'Earnings · UC 77', title: 'Thu nhập', actions: [NotificationBell(onTap: () => go(context, 'p55'))]),
        body: FutureBuilder(
          future: _data,
          builder: (context, snap) {
            final d = _fresh ?? snap.data;
            if (d != null) return _body(d);
            return snap.hasError || PageConnection.of(context)?.offline == true
                ? _failed(() => setState(() => _data = _load())) : _loading();
          },
        ),
        footer: footnote('Bệnh nhân trả phí từng phiên; bạn nhận phần còn lại sau phí nền tảng. Hệ thống tự chuyển khoản '
            'từ ngày 05 hằng tháng cho các phiên của tháng trước.'),
      );

  Widget _body(EarningsSnapshot d) {
    final today = vnDay((widget.now ?? DateTime.now)());
    final month = DateTime(today.year, today.month);
    final mine = d.earnings.where((e) => e.earnedMonth == month).toList();
    final next = nextTransfer(d.earnings, d.rate, today);
    return gap(15, [
      cellGrid(cols: 2, [
        statCell('Thu nhập tháng này', vnd(earnedIn(d.earnings, month)), valueColor: T.primary),
        statCell('Chuyển ngày ${_ddmm(next.date)}', vnd(next.net),
            sub: 'Tổng ${vnd(next.gross)} − phí nền tảng trên tiền phiên ${vnd(next.commission)}'),
      ]),
      const KpiCard(),
      Text(
          d.bankLast4 == null
              ? 'Chưa có tài khoản đã xác minh — thu nhập được giữ tới khi có.'
              : 'Chuyển tự động vào tài khoản •••• ${d.bankLast4}.',
          key: const ValueKey('p29-bank'),
          style: serif(14, color: d.bankLast4 == null ? T.redDeep : T.n700, height: 1.45)),
      Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        SectionHead('Tháng ${_period(month)}'),
        ShellCard(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          child: Column(children: [
            if (mine.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Text('Chưa có phiên nào được ghi nhận tháng này.', style: serif(15, color: T.n600)),
              ),
            for (final e in mine)
              KV('${earningKind(e.kind)} · ${_ddmm(e.createdAt.toLocal())}',
                  money(_signed(e.amountVnd), color: e.amountVnd < 0 ? T.red : T.ink, size: 15)),
          ]),
        ),
      ]),
      ShellCard(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Column(children: [
          NavRow('Lịch sử từng phiên', onTap: () => go(context, 'p28')),
          NavRow('Lịch sử chuyển khoản', onTap: () => go(context, 'p30')),
          NavRow('Thông tin nhận thanh toán', onTap: () => go(context, 'p32')),
        ]),
      ),
    ]);
  }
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
                if (p.gatewayRef != null) Text('Mã ${p.gatewayRef}', style: serif(13, color: T.n600)),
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
            kicker: 'Payout history · UC 89', title: 'Lịch sử chuyển khoản', back: true, onBack: () => back(context)),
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
        top: PharmTopBar(kicker: 'Payout · UC 90', title: 'Chi tiết kỳ', back: true, onBack: () => back(context)),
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

/// DFOI-380: KPI tháng gần nhất và thưởng. Không có dữ liệu thì không hiện gì.
class KpiCard extends StatelessWidget {
  const KpiCard({super.key});
  @override
  Widget build(BuildContext context) => FutureBuilder<Kpi?>(
        future: EarningsRepo.kpi(),
        builder: (context, snap) {
          final k = snap.data;
          if (k == null) return const SizedBox.shrink();
          final pct = (k.acceptanceRate * 100).round();
          return Padding(
            padding: const EdgeInsets.only(top: 16),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              SectionHead('KPI THÁNG ${k.month.month}/${k.month.year}'),
              KV('Đánh giá', Text(k.ratingAvg == null ? '${k.ratingsCount} lượt' : '${k.ratingAvg!.toStringAsFixed(1)} · ${k.ratingsCount} lượt')),
              KV('Tỉ lệ nhận yêu cầu', Text('$pct%')),
              KV('Phiên chat đã giải quyết', Text('${k.resolvedChats}')),
              // Huy 13/11: giá trị dài trong KV tràn và đẩy nhãn thành một chữ mỗi dòng — điều kiện tách xuống dòng riêng.
              KV('Thưởng KPI', k.eligible ? money(vnd(k.bonusVnd)) : const Text('Chưa đủ điều kiện'),
                  bottom: k.eligible ? const BorderSide(color: T.n300) : BorderSide.none),
              if (!k.eligible)
                Container(
                  padding: const EdgeInsets.only(bottom: 10),
                  decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: T.n300))),
                  child: Text('Cần ≥ 10 đánh giá và điểm trung bình ≥ 4.0.',
                      style: serif(12.5, color: T.n700, height: 1.45)),
                ),
            ]),
          );
        },
      );
}
