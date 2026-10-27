// Group H — Earnings & payout (UC 77/78 · 89/90, DFOI-32/33).
// There is no wallet and no balance: Admin transfers manually by the 5th for the
// previous calendar month. 30.000 đ per consultation session with a voice/video
// call connected for at least 60 s (061 payable_calls, 062 payout_rate_per_call).
// Durations come from server-side call records only; the app never reports them.
import 'package:flutter/material.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';
import '../data/earnings_repo.dart';
import '../design.dart';
import '../tab_shell.dart';
import 'dart:convert';

String _num(int amount) => vnd(amount).replaceAll(' đ', '');
String _two(int n) => n.toString().padLeft(2, '0');
String _ddmm(DateTime d) => '${_two(d.day)}.${_two(d.month)}';
String _ddmmyyyy(DateTime d) => '${_ddmm(d)}.${d.year}';
String _time(DateTime d) => '${_ddmmyyyy(d)} · ${_two(d.hour)}:${_two(d.minute)}:${_two(d.second)}';
String _duration(int s) => s < 60 ? '$s giây' : '${s ~/ 60} phút${s % 60 == 0 ? '' : ' ${s % 60} giây'}';
String _type(String t) => t == 'VIDEO' ? 'video' : 'thoại';

Widget _loading() => const Padding(
    padding: EdgeInsets.only(top: 40), child: Center(child: CircularProgressIndicator(color: T.primary)));

Widget _failed(VoidCallback retry) => Column(children: [
      Text('Chưa tải được dữ liệu thu nhập.', style: serif(14, color: T.n700)),
      const SizedBox(height: 12),
      Btn.outline('Thử lại', onTap: retry),
    ]);

/// 29 · Thu nhập & thanh toán — earnings and payout status (UC 77/78). Tab **Thu nhập**.
typedef EarningsSnapshot = (MonthEarnings, List<Payout>, Map<DateTime, int>);

class P29Earnings extends StatefulWidget {
  final Future<EarningsSnapshot> Function()? load;
  const P29Earnings({super.key, this.load});
  @override
  State<P29Earnings> createState() => _P29EarningsState();
}

class _P29EarningsState extends State<P29Earnings>
    with PharmacistTabRefresh<P29Earnings> {
  (MonthEarnings, List<Payout>, Map<DateTime, int>)? _cached;
  String? _cacheKey;
  String _keyOf((MonthEarnings, List<Payout>, Map<DateTime, int>) data) => jsonEncode([
    data.$1.month.toIso8601String(), data.$1.rateVnd,
    [for (final c in data.$1.calls) [c.id, c.sessionId, c.type, c.connectedAt?.toIso8601String(), c.endedAt?.toIso8601String(), c.connectedSeconds, c.payable]],
    [for (final p in data.$2) [p.id, p.period.toIso8601String(), p.payableCalls, p.rateVnd, p.amountVnd, p.dueDate.toIso8601String(), p.status, p.paidAt?.toIso8601String()]],
    [for (final e in data.$3.entries) [e.key.toIso8601String(), e.value]],
  ]);
  @override
  Future<void> refreshTab() async {
    try {
      final data = await _load();
      if (!mounted) return;
      final key = _keyOf(data);
      if (key == _cacheKey) return;
      setState(() {
        _cached = data;
        _cacheKey = key;
        _data = Future.value(data);
      });
    } catch (_) {
      // Keep the last successful screen during a failed background check.
    }
  }
  late Future<(MonthEarnings, List<Payout>, Map<DateTime, int>)> _data = _load();

  Future<EarningsSnapshot> _load() async {
    if (widget.load != null) return widget.load!();
    return (await EarningsRepo.month(), await EarningsRepo.payouts(), await EarningsRepo.monthlyCalls());
  }

  @override
  Widget build(BuildContext context) => FutureBuilder(
        future: _data,
        builder: (context, snap) {
          if (snap.hasData) {
            _cached = snap.data;
            _cacheKey = _keyOf(snap.data!);
          }
          final data = _cached;
          return PScreen(
            bottom: const PharmTabBar(active: 'p29'),
            onRefresh: refreshPage,
            top: InkHeader(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(T.pageH, 12, T.pageH, 8),
                child: Text('Thu nhập', style: serif(28, weight: FontWeight.w700, height: 1.2)),
              ),
            ),
            body: snap.hasError && data == null
                ? _failed(() => setState(() => _data = _load()))
                : data == null
                    ? _loading()
                    : gap(14, [_header(data.$1, data.$2), _body(context, data.$1, data.$3)]),
            footer: footnote(
                'Admin chuyển khoản thủ công trước ngày 05 hằng tháng cho các phiên trong tháng trước. Chưa ghi nhận đúng hạn thì kỳ đó chuyển sang Quá hạn.'),
          );
        },
      );

  /// Thẻ tạm tính tháng này (số lớn) và thẻ kỳ thanh toán gần nhất.
  Widget _header(MonthEarnings now, List<Payout> payouts) {
    final last = payouts.firstOrNull;
    final late = last?.status == 'OVERDUE';
    final when = last == null
        ? 'Kỳ đầu tiên được chốt vào ngày 01 tháng sau'
        : switch (last.status) {
            'PAID' => 'Đã trả ngày ${_ddmm(last.paidAt ?? last.dueDate)}',
            'OVERDUE' => 'Quá hạn từ ${_ddmm(last.dueDate)} — đã nhắc Admin',
            _ => 'Sẽ được trả trước ngày ${_ddmm(last.dueDate)}',
          };
    return gap(14, [
      ShellCard(
        radius: 28,
        padding: const EdgeInsets.all(20),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Tháng ${_two(now.month.month)} tạm tính', style: serif(14, color: T.n700)),
          const SizedBox(height: 4),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: RichText(
              text: TextSpan(
                text: '${_num(now.amountVnd)} ',
                style: serif(40, weight: FontWeight.w700, height: 1.15, spacing: -1, tabular: true),
                children: [TextSpan(text: 'đ', style: serif(20, color: T.n700))],
              ),
            ),
          ),
          const SizedBox(height: 6),
          Text('${now.payableCalls} phiên có cuộc gọi từ 1 phút × ${vnd(now.rateVnd)}',
              style: serif(15, color: T.n700, height: 1.45)),
        ]),
      ),
      ShellCard(
        child: Row(children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
                color: late ? T.redTint : T.tint, shape: BoxShape.circle),
            child: Icon(
                last?.status == 'PAID'
                    ? PhosphorIconsRegular.check
                    : late
                        ? PhosphorIconsRegular.warning
                        : PhosphorIconsRegular.clock,
                size: 22,
                color: late ? T.red : T.ink),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(
                  last == null
                      ? 'Kỳ thanh toán'
                      : 'Kỳ tháng ${_two(last.period.month)} · ${vnd(last.amountVnd)}',
                  style: serif(16, weight: FontWeight.w600, height: 1.4)),
              Text(when, style: serif(14, color: late ? T.red : T.n700, height: 1.4)),
              if (last != null)
                Text('${last.payableCalls} phiên tính tiền', style: serif(13, color: T.n700)),
            ]),
          ),
          if (last != null) ...[
            const SizedBox(width: 8),
            late ? const Pill.alert('Quá hạn') : Pill(last.label),
          ],
        ]),
      ),
    ]);
  }

  Widget _body(BuildContext context, MonthEarnings now, Map<DateTime, int> history) {
    int count(bool Function(EarningCall) f) => now.calls.where(f).length;
    final video = count((c) => c.payable && c.type == 'VIDEO');
    final voice = count((c) => c.payable && c.type == 'VOICE');
    final unpaid = count((c) => !c.payable);
    final peak = history.values.fold(1, (a, b) => a > b ? a : b);
    final m = _two(now.month.month);
    return gap(14, [
      Panel('',
          icon: PhosphorIconsRegular.info,
          child: RichText(
            text: TextSpan(
              style: serif(14, height: 1.5, color: T.ink),
              children: [
                const TextSpan(text: 'Mỗi phiên tư vấn có cuộc gọi thoại/video kết nối từ 1 phút được tính '),
                TextSpan(text: vnd(now.rateVnd), style: serif(14, weight: FontWeight.w700, height: 1.5, color: T.ink)),
                const TextSpan(
                    text: '. Gọi lại trong cùng phiên không tính thêm. Tư vấn bằng tin nhắn không phát sinh thu nhập.'),
              ],
            ),
          )),
      Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        SectionHead('Tháng $m · đang chạy, chưa chốt'),
        ShellCard(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          child: Column(children: [
            KV('Phiên có gọi video', money('$video phiên', size: 15)),
            KV('Phiên có gọi thoại', money('$voice phiên', size: 15)),
            KV('Cuộc không tính tiền', money('$unpaid cuộc · 0 đ', color: T.n600, size: 15)),
            KV('Phiên × đơn giá', money('${now.payableCalls} × ${vnd(now.rateVnd)}', size: 15)),
            KV.total('Tạm tính', money(vnd(now.amountVnd), size: 17, w: FontWeight.w700)),
          ]),
        ),
      ]),
      Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const SectionHead('Phiên tính tiền 6 tháng'),
        ShellCard(
          padding: const EdgeInsets.fromLTRB(16, 20, 16, 12),
          child: barChart([
            for (final (i, e) in history.entries.indexed)
              (_two(e.key.month), 4 + 100 * e.value / peak, i == history.length - 1 ? T.primary : T.tint2),
          ], height: 118, activeLabel: T.ink),
        ),
      ]),
      ShellCard(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Column(children: [
          NavRow('Lịch sử thanh toán', onTap: () => go(context, 'p30')),
          NavRow('Thông tin nhận thanh toán', onTap: () => go(context, 'p32')),
          NavRow('Cuộc gọi tháng $m', onTap: () => go(context, 'p33')),
        ]),
      ),
    ]);
  }
}

/// 30 · Lịch sử thanh toán — closed payout periods (UC 89/90, DFOI-33).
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
  String? _filter; // null = tất cả; PENDING | PAID | OVERDUE

  Widget _period(BuildContext context, Payout p) => GestureDetector(
        onTap: () => go(context, 'p33', p),
        behavior: HitTestBehavior.opaque,
        child: Container(
          margin: const EdgeInsets.only(bottom: 10),
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(color: T.shell, borderRadius: BorderRadius.circular(20)),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(children: [
                      Flexible(
                          child: Text('Tháng ${_two(p.period.month)}.${p.period.year}',
                              overflow: TextOverflow.ellipsis, style: serif(16, weight: FontWeight.w600))),
                      const SizedBox(width: 8),
                      payoutPill(p.label),
                    ]),
                    const SizedBox(height: 3),
                    Text(
                        '${p.payableCalls} phiên · ${p.status == 'PAID' ? 'trả ${_ddmm(p.paidAt ?? p.dueDate)}' : 'đến hạn ${_ddmm(p.dueDate)}'}',
                        style: serif(14, color: T.n700)),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              money(vnd(p.amountVnd), size: 16, w: FontWeight.w700, color: p.status == 'OVERDUE' ? T.red : T.ink),
            ],
          ),
        ),
      );

  Widget _chip(String label, String? value) {
    final on = _filter == value;
    return GestureDetector(
      onTap: () => setState(() => _filter = value),
      child: Chip2(label, selected: on),
    );
  }

  @override
  Widget build(BuildContext context) => PScreen(
        bottom: const PharmTabBar(active: 'p29'),
        top: PharmTopBar(
            kicker: 'Payout history · UC 89', title: 'Lịch sử thanh toán', back: true, onBack: () => back(context)),
        body: FutureBuilder(
          future: _data,
          builder: (context, snap) {
            if (snap.hasError) return _failed(() => setState(() { _data = _fetch(); }));
            if (!snap.hasData) return _loading();
            final all = snap.data!;
            if (all.isEmpty) {
              return Padding(
                padding: const EdgeInsets.only(top: 24),
                child: Text('Bạn chưa có lịch sử thanh toán nào.', style: serif(14, color: T.n700)),
              );
            }
            final shown = all.where((p) => _filter == null || p.status == _filter).toList();
            final paid = all.where((p) => p.status == 'PAID').fold(0, (a, p) => a + p.amountVnd);
            final open = all.where((p) => p.status != 'PAID').toList();
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                chips([
                  _chip('Tất cả', null),
                  _chip('Chờ trả', 'PENDING'),
                  _chip('Đã trả', 'PAID'),
                  _chip('Quá hạn', 'OVERDUE'),
                ]),
                const SizedBox(height: 14),
                const SectionHead('Kỳ thanh toán'),
                for (final p in shown) _period(context, p),
                if (shown.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: Text('Không có kỳ nào ở trạng thái này.', style: serif(13, color: T.n600)),
                  ),
                const SizedBox(height: 16),
                cellGrid(cols: 2, [
                  statCell('Tổng đã nhận', _num(paid),
                      unit: ' đ', valueColor: T.primary, pad: const EdgeInsets.symmetric(horizontal: 13, vertical: 12)),
                  statCell('Đang chờ', _num(open.fold(0, (a, p) => a + p.amountVnd)),
                      unit: ' đ',
                      sub: '${open.length} kỳ chưa ghi nhận',
                      subColor: open.any((p) => p.status == 'OVERDUE') ? T.redDeep : T.n700,
                      pad: const EdgeInsets.symmetric(horizontal: 13, vertical: 12)),
                ]),
              ],
            );
          },
        ),
        footer: footnote(
            'Kỳ Quá hạn hiển thị màu đỏ và nhắc Admin mỗi ngày cho tới khi được ghi nhận là Đã trả. Chênh lệch gửi qua mục Khiếu nại kèm tháng của kỳ.'),
      );
}

/// 31 · Chi tiết cuộc gọi — one call record (DFOI-32). Route arg: `(EarningCall, rate)`.
class P31CallRecord extends StatelessWidget {
  const P31CallRecord({super.key});
  @override
  Widget build(BuildContext context) {
    final arg = ModalRoute.of(context)?.settings.arguments;
    final (call, rate) = arg is (EarningCall, int) ? arg : (MonthEarnings.sample(vnMonth()).calls.first, 30000);
    final amount = call.payable ? rate : 0;
    final why = call.payable
        ? 'Phiên này có cuộc gọi kết nối từ 1 phút nên được tính ${vnd(rate)}.'
        : call.connectedSeconds < 60
            ? 'Cuộc gọi kết nối dưới 1 phút nên không tính tiền.'
            : 'Phiên này đã có một cuộc gọi khác được tính tiền; gọi lại trong cùng phiên không tính thêm.';
    return PScreen(
      top: PharmTopBar(
          kicker: 'Call record · DFOI-32', title: 'Cuộc gọi ${_type(call.type)}', back: true, onBack: () => back(context)),
      body: gap(16, [
        Container(
          padding: const EdgeInsets.only(bottom: 14),
          decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: T.ink))),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    microLabel(call.payable ? 'Phiên này tính tiền' : 'Không tính tiền', size: 11, track: 0.1),
                    const SizedBox(height: 3),
                    RichText(
                      text: TextSpan(
                        text: '${_num(amount)} ',
                        style: serif(34, weight: FontWeight.w600, height: 1.05, color: T.primary, tabular: true),
                        children: [TextSpan(text: 'đ', style: serif(15, color: T.n700))],
                      ),
                    ),
                  ],
                ),
              ),
              if (call.endedAt != null) Pill('Vào kỳ ${_two(vnMonth(call.endedAt).month)}'),
            ],
          ),
        ),
        Column(children: [
          const SectionHead('Cách tính'),
          KV('Bắt đầu kết nối', money(call.connectedAt == null ? 'Không kết nối' : _time(call.connectedAt!))),
          KV('Kết thúc', money(call.endedAt == null ? '—' : _time(call.endedAt!))),
          KV('Thời lượng kết nối', money(_duration(call.connectedSeconds))),
          KV('Đơn giá', money('${vnd(rate)} / phiên')),
          KV.total('Thành tiền', money(vnd(amount), color: T.primary, size: 16, w: FontWeight.w600)),
          const SizedBox(height: 8),
          Text(why, style: serif(11.5, height: 1.5, color: T.n700)),
        ]),
        Panel.neutral(
            'Thời lượng do máy chủ ghi từ lúc hai bên cùng vào cuộc gọi tới lúc gác máy. Tin nhắn không phát sinh thu nhập.'),
      ]),
    );
  }
}

/// 33 · Chi tiết kỳ — một kỳ đã chốt (route arg [Payout]) hoặc tháng đang chạy (không arg). UC 89, DFOI-32/33.
class P33PayoutPeriod extends StatefulWidget {
  const P33PayoutPeriod({super.key});
  @override
  State<P33PayoutPeriod> createState() => _P33PayoutPeriodState();
}

class _P33PayoutPeriodState extends State<P33PayoutPeriod> {
  Payout? _payout;
  Future<MonthEarnings>? _data;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_data != null) return;
    final arg = ModalRoute.of(context)?.settings.arguments;
    _payout = arg is Payout ? arg : null;
    _data = EarningsRepo.month(_payout?.period);
  }

  Widget _call(BuildContext context, EarningCall c, int rate) => GestureDetector(
        onTap: () => go(context, 'p31', (c, rate)),
        behavior: HitTestBehavior.opaque,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 11),
          decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: T.n300))),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('Gọi ${_type(c.type)} · ${c.endedAt == null ? '—' : _ddmm(c.endedAt!)}',
                      style: serif(14, weight: FontWeight.w600)),
                  const SizedBox(height: 2),
                  Text(c.payable ? 'Tính tiền' : c.connectedSeconds < 60 ? 'Dưới 1 phút' : 'Gọi lại cùng phiên',
                      style: serif(11.5, color: T.n700)),
                ]),
              ),
              const SizedBox(width: 10),
              Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                money(vnd(c.payable ? rate : 0), size: 14.5, w: FontWeight.w600, color: c.payable ? T.ink : T.n600),
                const SizedBox(height: 2),
                Text(_duration(c.connectedSeconds), style: serif(11, color: T.n700)),
              ]),
            ],
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final p = _payout;
    final month = p?.period ?? vnMonth();
    return PScreen(
      top: PharmTopBar(
        kicker: p == null ? 'Tháng đang chạy · chưa chốt' : 'Payout period · UC 89',
        title: 'Kỳ tháng ${_two(month.month)}.${month.year}',
        back: true,
        onBack: () => back(context),
      ),
      body: FutureBuilder(
        future: _data,
        builder: (context, snap) {
          if (snap.hasError) return _failed(() => setState(() { _data = EarningsRepo.month(p?.period); }));
          if (!snap.hasData) return _loading();
          final m = snap.data!;
          // Kỳ đã chốt: số liệu là của dòng chi trả (đơn giá lúc chốt), không tính lại.
          final rate = p?.rateVnd ?? m.rateVnd;
          final end = DateTime(m.month.year, m.month.month + 1, 0);
          return gap(16, [
            Column(children: [
              SectionHead(p == null ? 'Tạm tính' : 'Kỳ này'),
              KV('Khoảng tính', money('${_ddmm(m.month)} — ${_ddmmyyyy(end)}')),
              if (p != null) KV('Ngày đến hạn trả', money(_ddmmyyyy(p.dueDate))),
              KV('Phiên tính tiền', money('${p?.payableCalls ?? m.payableCalls} phiên')),
              KV('Đơn giá', money('${vnd(rate)} / phiên')),
              if (p != null) KV('Trạng thái', payoutPill(p.label)),
              if (p?.paidAt != null) KV('Ngày trả', money(_ddmmyyyy(p!.paidAt!))),
              KV.total(p == null ? 'Tạm tính' : 'Phải trả',
                  money(vnd(p?.amountVnd ?? m.amountVnd), color: T.primary, size: 16, w: FontWeight.w600)),
            ]),
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SectionHead('Cuộc gọi', trailing: Pill.neutral('${m.calls.length} cuộc')),
                for (final c in m.calls) _call(context, c, rate),
                if (m.calls.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: Text('Chưa có cuộc gọi nào trong kỳ này.', style: serif(13, color: T.n600)),
                  ),
              ],
            ),
            Panel.neutral('Phiên tư vấn chỉ nhắn tin không nằm trong bảng trên vì tin nhắn không phát sinh thu nhập.'),
          ]);
        },
      ),
      footer: footnote(
          'Admin chuyển khoản thủ công theo thông tin nhận tiền đã xác minh, rồi ghi nhận kỳ là Đã trả kèm ngày trả.'),
    );
  }
}
