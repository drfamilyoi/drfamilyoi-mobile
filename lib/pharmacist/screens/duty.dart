// Group C — Duty console (UC 55 On/Off Duty, UC 79 analytics).
// BR-59: a single manual toggle, green on duty and red off duty.
import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/material.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';
import '../data/backend.dart';
import '../data/earnings_repo.dart';
import '../data/pharmacist_repo.dart';
import '../data/session.dart';
import '../design.dart';

/// 11 · Trang chủ — duty console. Tab **Ca trực**. Một màn, hai trạng thái
/// theo `pharmacist_profiles.on_duty` (BR-59): xanh Trong ca, đỏ Ngoài ca.
/// Route `p12` (ngoài ca) dựng đúng màn này: trạng thái nằm ở dữ liệu chứ
/// không ở route, nên mở app lúc đang ngoài ca thấy đỏ như bệnh nhân thấy.
class P11DutyConsole extends StatefulWidget {
  /// Thay cho Supabase trong test.
  final Future<PharmProfile> Function()? load;
  final Future<void> Function(bool onDuty)? save;
  final Future<DutyNumbers> Function()? loadNumbers;
  const P11DutyConsole({super.key, this.load, this.save, this.loadNumbers});
  @override
  State<P11DutyConsole> createState() => _P11DutyConsoleState();
}

class _P11DutyConsoleState extends State<P11DutyConsole> {
  late final _load = widget.load ?? PharmacistRepo.profile;
  late final _save = widget.save ?? PharmacistRepo.setDuty;
  late final _loadNumbers = widget.loadNumbers ?? EarningsRepo.duty;
  PharmProfile? _profile;

  /// null khi đang tải hoặc tải hỏng: các ô số hiện "—".
  DutyNumbers? _numbers;
  bool _onDuty = false;
  bool _saving = false;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _fetch();
    _fetchNumbers();
  }

  /// Tách khỏi [_fetch]: số liệu hỏng không được chặn nút trực.
  Future<void> _fetchNumbers() async {
    try {
      final n = await _loadNumbers();
      if (mounted) setState(() => _numbers = n);
    } catch (_) {
      // Giữ "—"; P29 là nơi báo lỗi thu nhập đầy đủ.
    }
  }

  Future<void> _fetch() async {
    try {
      final p = await _load();
      if (!mounted) return;
      setState(() {
        _profile = p;
        _onDuty = p.onDuty;
      });
    } on PharmError {
      if (mounted) setState(() => _failed = true);
    }
  }

  /// Đổi màu ngay rồi mới lưu; lưu hỏng thì trả về như cũ và báo lỗi.
  Future<void> _setDuty(bool value) async {
    if (_saving || value == _onDuty) return;
    setState(() {
      _onDuty = value;
      _saving = true;
    });
    try {
      await _save(value);
    } on PharmError catch (e) {
      if (mounted) {
        setState(() => _onDuty = !value);
        notify(context, e.message, bad: true);
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  /// p13 không tự lưu: nó trả về lựa chọn, màn này lưu.
  Future<void> _openToggle() async {
    // Không `pushNamed<bool>`: onGenerateRoute dựng route `<dynamic>`, ép kiểu
    // sang Route<bool?> là lỗi lúc chạy.
    final picked = await Navigator.of(context).pushNamed('p13', arguments: _onDuty);
    if (picked is bool) await _setDuty(picked);
  }

  @override
  Widget build(BuildContext context) {
    final p = _profile;
    if (p == null) {
      return PScreen(
        bottom: const PharmTabBar(active: 'p11'),
        body: _failed
            ? Column(children: [
                Text('Chưa tải được trạng thái trực.', style: serif(14, color: T.n700)),
                const SizedBox(height: 12),
                Btn.outline('Thử lại', onTap: () {
                  setState(() => _failed = false);
                  _fetch();
                }),
              ])
            : const Padding(
                padding: EdgeInsets.only(top: 40),
                child: Center(child: CircularProgressIndicator(color: T.primary))),
      );
    }
    final name = p.fullName.isNotEmpty ? p.fullName : currentSession.value.fullName;
    // BR-12 · đang tạm ngưng thì không đổi trạng thái, giống p07.
    final toggle = p.suspended || _saving ? null : _openToggle;
    return _onDuty ? _onDutyView(name, toggle) : _offDutyView(p, name, toggle);
  }

  // ponytail: Expanded — the three stats share the row width like the CSS flex row.
  Widget _inlineStat(String label, Widget value) => Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            microLabel(label, color: T.onInk60, size: 9, track: 0.14),
            const SizedBox(height: 2),
            // Số tiền bảy chữ số không vừa một phần ba hàng ở 390 px.
            FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: value),
          ],
        ),
      );

  /// "—" khi chưa có số liệu, không thì số tiền không kèm " đ" (đơn vị vẽ nhỏ riêng).
  String _amount(int Function(DutyNumbers n) sessions) {
    final n = _numbers;
    return n == null ? '—' : vnd(sessions(n) * n.rateVnd).replaceAll(' đ', '');
  }

  String _count(int Function(DutyNumbers n) sessions) {
    final n = _numbers;
    return n == null ? '—' : '${sessions(n)}';
  }

  Widget _payoutTodo(Payout po) {
    final late = po.status == 'OVERDUE';
    final color = late ? T.redDeep : T.ink;
    return _Todo(
      onTap: () => goRoot(context, 'p29'),
      arrow: late ? T.red : T.primary,
      child: RichText(
        text: TextSpan(
          style: serif(14, color: color),
          children: [
            TextSpan(text: 'Kỳ tháng ${_two(po.period.month)} · '),
            TextSpan(
                text: vnd(po.amountVnd),
                style: serif(14, weight: FontWeight.w600, color: color)),
            TextSpan(
                text: late
                    ? ' — quá hạn từ ${_ddmm(po.dueDate)}'
                    : ' — trả ngày ${_ddmm(po.dueDate)}'),
          ],
        ),
      ),
    );
  }

  Widget _big(String v, {String? unit, Color color = T.onInk, String? unit2, String? v2}) =>
      RichText(
        text: TextSpan(
          text: v,
          style: serif(20, weight: FontWeight.w600, color: color, tabular: true),
          children: [
            if (unit != null) TextSpan(text: unit, style: serif(11, color: T.onInk60)),
            if (v2 != null)
              TextSpan(
                  text: v2,
                  style: serif(20, weight: FontWeight.w600, color: color, tabular: true)),
            if (unit2 != null) TextSpan(text: unit2, style: serif(11, color: T.onInk60)),
          ],
        ),
      );

  Widget _onDutyView(String name, VoidCallback? toggle) => PScreen(
        bottom: const PharmTabBar(active: 'p11'),
        top: InkHeader(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(T.pageH, 9, T.pageH, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          microLabel('Duty console · UC 55',
                              color: T.accent, size: 10, track: 0.19),
                          const SizedBox(height: 3),
                          Text(name,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: serif(23,
                                  weight: FontWeight.w600,
                                  height: 1.06,
                                  color: T.onInk)),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    DutyBadge(true, onTap: toggle),
                  ],
                ),
                const SizedBox(height: 13),
                Container(height: 1, color: T.onInk22),
                const SizedBox(height: 11),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _inlineStat('Tính tiền hôm nay',
                        _big(_count((n) => n.payableOn(vnDay())), unit: ' phiên')),
                    const SizedBox(width: 18),
                    _inlineStat('Thu nhập hôm nay',
                        _big(_amount((n) => n.payableOn(vnDay())), unit: ' đ', color: T.accent)),
                    const SizedBox(width: 18),
                    _inlineStat('Tạm tính T${vnMonth().month}',
                        _big(_amount((n) => n.payableIn(vnMonth())), unit: ' đ')),
                  ],
                ),
              ],
            ),
          ),
        ),
        body: gap(15, [
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(color: T.tint, border: Border.all(color: T.primary)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    const PhosphorIcon(PhosphorIconsDuotone.broadcast,
                        size: 15, color: T.deep),
                    const SizedBox(width: 8),
                    microLabel('Nhận tư vấn tức thì',
                        color: T.deep, size: 10, track: 0.16),
                  ],
                ),
                const SizedBox(height: 8),
                RichText(
                  text: TextSpan(
                    style: serif(13.5, height: 1.5, color: T.deep),
                    children: [
                      const TextSpan(
                          text:
                              'Bạn đang hiển thị màu xanh với bệnh nhân Gold. Họ gọi thoại, gọi video hoặc nhắn tin được ngay — '),
                      TextSpan(
                          text: 'tin nhắn không vào hàng đợi gọi',
                          style: serif(13.5,
                              weight: FontWeight.w600, height: 1.5, color: T.deep)),
                      const TextSpan(text: '.'),
                    ],
                  ),
                ),
                // Lối vào p15 cho tới khi có yêu cầu tức thì thật. Chỉ bản debug.
                if (kDebugMode) ...[
                  const SizedBox(height: 11),
                  Btn('Mô phỏng yêu cầu tức thì đến',
                      pad: 12, size: 13.5, onTap: () => go(context, 'p15')),
                ],
              ],
            ),
          ),
          Column(
            children: [
              SectionHead('Phiên đang mở',
                  trailing:
                      LinkBtn('Xem hàng đợi', size: 12, onTap: () => goRoot(context, 'p17'))),
              GestureDetector(
                onTap: () => go(context, 'p19'),
                behavior: HitTestBehavior.opaque,
                child: Container(
                  padding: const EdgeInsets.symmetric(vertical: 13),
                  decoration: const BoxDecoration(
                      border: Border(bottom: BorderSide(color: T.n300))),
                  child: Row(
                    children: [
                      const Avatar('NL', size: 38, border: null),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('Nguyễn Thị Lan · 68',
                                style: serif(14.5, weight: FontWeight.w600)),
                            const SizedBox(height: 2),
                            Text('ĐTĐ type 2 · Tăng huyết áp · 4 thuốc',
                                style: serif(11.5, color: T.n700)),
                          ],
                        ),
                      ),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          microLabel('Chưa trả lời',
                              color: T.redDeep, size: 10, track: 0.1),
                          const SizedBox(height: 3),
                          money('2 phút', size: 12, color: T.n700),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          Column(
            children: [
              const SectionHead('Việc cần làm'),
              _Todo(
                onTap: () => go(context, 'p24'),
                child: RichText(
                  text: TextSpan(
                    style: serif(14),
                    children: [
                      const TextSpan(text: 'Ghi chú ca '),
                      TextSpan(text: '#2841', style: serif(14, weight: FontWeight.w600)),
                      const TextSpan(text: ' chưa hoàn tất'),
                    ],
                  ),
                ),
              ),
              _Todo(
                onTap: () => go(context, 'p09'),
                arrow: T.red,
                child: Text('CME hết hiệu lực sau 41 ngày',
                    style: serif(14, color: T.redDeep)),
              ),
              _Todo(
                onTap: () => goRoot(context, 'p46'),
                child: RichText(
                  text: TextSpan(
                    style: serif(14),
                    children: [
                      TextSpan(
                          text: '3 yêu cầu đặt lịch',
                          style: serif(14, weight: FontWeight.w600)),
                      const TextSpan(text: ' đang chờ bạn duyệt'),
                    ],
                  ),
                ),
              ),
              if (_numbers?.openPayout case final po?) _payoutTodo(po),
            ],
          ),
        ]),
        footer: Btn.outline('Xem thống kê của tôi', onTap: () => go(context, 'p14')),
      );

  /// Ngoài ca (BR-59, đỏ) — từng là p12.
  Widget _offDutyView(PharmProfile p, String name, VoidCallback? toggle) => PScreen(
        bottom: const PharmTabBar(active: 'p11'),
        top: InkHeader(
          rule: T.onInk22,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(T.pageH, 9, T.pageH, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          microLabel('Off duty · UC 55',
                              color: T.reminder, size: 10, track: 0.19),
                          const SizedBox(height: 3),
                          Text(name,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: serif(23,
                                  weight: FontWeight.w600,
                                  height: 1.06,
                                  color: const Color(0xD9F3F2F2))),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    DutyBadge(false, onTap: toggle),
                  ],
                ),
                const SizedBox(height: 13),
                Container(height: 1, color: T.onInk22),
                const SizedBox(height: 11),
                Text(
                    'Bệnh nhân thấy bạn màu đỏ và không chọn được bạn cho tư vấn tức thì. Lịch hẹn đã xác nhận vẫn diễn ra bình thường.',
                    style: serif(13, height: 1.5, color: T.onInk70)),
              ],
            ),
          ),
        ),
        body: gap(16, [
          // Vào ca chỉ một chạm; ra ca mới cần sheet p13 để cảnh báo.
          Btn('Vào ca',
              bg: T.green,
              pad: 15,
              icon: PhosphorIconsDuotone.broadcast,
              onTap: toggle == null ? null : () => _setDuty(true)),
          Text(
              'Khung giờ hôm nay: 14:00 — 18:00. Hệ thống chỉ nhắc khi khung giờ bắt đầu — trạng thái không bao giờ tự đổi.',
              style: serif(11.5, color: T.n700, height: 1.5)),
          Btn.outline('Xem lời nhắc vào ca', onTap: () => go(context, 'p45')),
          Column(
            children: [
              const SectionHead('Tổng kết'),
              const SizedBox(height: 12),
              cellGrid(cols: 2, [
                statCell('Tính tiền hôm qua', _count((n) => n.payableOn(_yesterday())),
                    unit: _numbers == null ? null : ' phiên',
                    valueSize: 25,
                    valueColor: T.primary,
                    pad: const EdgeInsets.symmetric(horizontal: 13, vertical: 12)),
                statCell('Thu nhập hôm qua', _amount((n) => n.payableOn(_yesterday())),
                    unit: ' đ',
                    valueSize: 25,
                    valueColor: T.primary,
                    pad: const EdgeInsets.symmetric(horizontal: 13, vertical: 12)),
                statCell('Tạm tính T${vnMonth().month}', _amount((n) => n.payableIn(vnMonth())),
                    unit: ' đ',
                    valueSize: 25,
                    pad: const EdgeInsets.symmetric(horizontal: 13, vertical: 12)),
                statCell('Đánh giá TB',
                    p.ratingCount == 0 ? '—' : p.ratingAvg.toStringAsFixed(1),
                    sub: p.ratingCount == 0 ? 'Chưa có lượt nào' : 'Trên ${p.ratingCount} lượt',
                    valueSize: 25,
                    pad: const EdgeInsets.symmetric(horizontal: 13, vertical: 12)),
              ]),
            ],
          ),
          Column(
            children: [
              const SectionHead('Vẫn làm được khi ngoài ca'),
              NavRow('Duyệt 3 yêu cầu đặt lịch', onTap: () => goRoot(context, 'p46')),
              NavRow('Hoàn tất ghi chú phiên #2841', onTap: () => go(context, 'p24')),
              NavRow('Xem 2 đánh giá mới', onTap: () => go(context, 'p27')),
              NavRow('Thu nhập & thanh toán', onTap: () => goRoot(context, 'p29')),
            ],
          ),
        ]),
      );
}

String _two(int n) => n.toString().padLeft(2, '0');
String _ddmm(DateTime d) => '${_two(d.day)}.${_two(d.month)}';

DateTime _yesterday() {
  final t = vnDay();
  return DateTime(t.year, t.month, t.day - 1);
}

class _Todo extends StatelessWidget {
  final Widget child;
  final VoidCallback? onTap;
  final Color arrow;
  const _Todo({required this.child, this.onTap, this.arrow = T.primary});
  @override
  Widget build(BuildContext context) => GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 12),
          decoration:
              const BoxDecoration(border: Border(bottom: BorderSide(color: T.n300))),
          child: Row(
            children: [
              Expanded(child: child),
              const SizedBox(width: 10),
              PhosphorIcon(PhosphorIconsDuotone.arrowRight, size: 17, color: arrow),
            ],
          ),
        ),
      );
}

/// 13 · Trạng thái trực — the single manual On Duty / Off Duty toggle
/// (UC 55, BR-59). Bottom sheet. Route argument là trạng thái hiện tại;
/// chọn xong thì pop lựa chọn (`bool`) về P11, P11 lưu. Sheet không tự lưu.
class P13DutyToggle extends StatelessWidget {
  const P13DutyToggle({super.key});

  Widget _option(BuildContext context,
          {required dynamic icon,
          required String title,
          required String desc,
          required bool value,
          required Color color,
          bool selected = false}) =>
      GestureDetector(
        onTap: () => Navigator.of(context).pop(value),
        behavior: HitTestBehavior.opaque,
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: selected ? color.withValues(alpha: 0.08) : null,
            border: Border.all(color: selected ? color : T.n300),
            borderRadius: BorderRadius.circular(2),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              PhosphorIcon(icon, size: 22, color: selected ? color : T.n800),
              const SizedBox(width: 13),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title,
                        style: serif(16,
                            weight: FontWeight.w600,
                            color: selected ? color : T.ink)),
                    const SizedBox(height: 2),
                    Text(desc,
                        style: serif(12.5, height: 1.45, color: T.n700)),
                  ],
                ),
              ),
              if (selected) ...[
                const SizedBox(width: 8),
                PhosphorIcon(PhosphorIconsDuotone.checkCircle, size: 20, color: color),
              ],
            ],
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final arg = ModalRoute.of(context)?.settings.arguments;
    final onDuty = arg is bool ? arg : null;
    return Scaffold(
        backgroundColor: Colors.transparent,
        body: Stack(
          children: [
            GestureDetector(
              onTap: () => back(context),
              child: Container(color: T.scrim),
            ),
            Align(
              alignment: Alignment.bottomCenter,
              child: Container(
                color: T.ground,
                padding: const EdgeInsets.fromLTRB(T.pageH, 18, T.pageH, 22),
                child: SafeArea(
                  top: false,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Center(
                        child: Container(
                          width: 44,
                          height: 4,
                          decoration: BoxDecoration(
                              color: T.n400, borderRadius: BorderRadius.circular(2)),
                        ),
                      ),
                      const SizedBox(height: 14),
                      microLabel('Duty status · UC 55',
                          color: T.primary, size: 10, track: 0.19),
                      const SizedBox(height: 5),
                      Text('Trạng thái trực của bạn',
                          style: serif(24, weight: FontWeight.w600, height: 1.1)),
                      const SizedBox(height: 16),
                      _option(context,
                          icon: PhosphorIconsDuotone.broadcast,
                          title: 'Trong ca',
                          desc:
                              'Hiển thị màu xanh. Bệnh nhân Gold gọi thoại, gọi video hoặc nhắn tin cho bạn được ngay.',
                          value: true,
                          color: T.green,
                          selected: onDuty == true),
                      const SizedBox(height: 9),
                      _option(context,
                          icon: PhosphorIconsDuotone.power,
                          title: 'Ngoài ca',
                          desc:
                              'Hiển thị màu đỏ và bị làm mờ ở màn hình bệnh nhân. Không nhận yêu cầu tức thì.',
                          value: false,
                          color: T.red,
                          selected: onDuty == false),
                      const SizedBox(height: 15),
                      Panel.neutral('',
                          icon: PhosphorIconsDuotone.calendarCheck,
                          child: RichText(
                            text: TextSpan(
                              style: serif(12, height: 1.5, color: T.n800),
                              children: [
                                const TextSpan(
                                    text: 'Trạng thái này không ảnh hưởng '),
                                TextSpan(
                                    text: 'lịch hẹn đã xác nhận',
                                    style: serif(12,
                                        weight: FontWeight.w600,
                                        height: 1.5,
                                        color: T.n800)),
                                const TextSpan(
                                    text:
                                        ' — slot đặt lịch do khung giờ bạn cấu hình quyết định.'),
                              ],
                            ),
                          )),
                      // Chỉ cảnh báo khi lựa chọn có thể là ra ca. Câu chung
                      // cho tới khi màn có số phiên đang mở thật.
                      if (onDuty != false) ...[
                        const SizedBox(height: 10),
                        Panel.alert(
                            'Ra ngoài ca không đóng các phiên đang mở — bạn vẫn phải trả lời các phiên đó.'),
                      ],
                      const SizedBox(height: 14),
                      Btn('Huỷ',
                          bg: Colors.transparent,
                          fg: T.ink,
                          border: T.ink,
                          pad: 12,
                          size: 13.5,
                          onTap: () => back(context)),
                      // ponytail: prototype-only entry so the suspended state
                      // (BR-12) is reachable without an Admin backend. Chỉ bản
                      // debug: ở bản phát hành nó cho dược sĩ đang hoạt động
                      // xem thông báo tạm ngưng giả.
                      if (kDebugMode) ...[
                        const SizedBox(height: 10),
                        Center(
                          child: LinkBtn('Mô phỏng tài khoản bị tạm ngưng',
                              size: 12,
                              color: T.n700,
                              onTap: () => goRoot(context, 'p49')),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      );
  }
}

/// 14 · Thống kê của tôi — pharmacist dashboard analytics (UC 79):
/// consultation counts, payable call minutes, earnings and average rating.
class P14Stats extends StatelessWidget {
  const P14Stats({super.key});
  @override
  Widget build(BuildContext context) => PScreen(
        bottom: const PharmTabBar(active: 'p11'),
        top: PharmTopBar(
          kicker: 'Analytics · UC 79',
          title: 'Thống kê của tôi',
          back: true,
          onBack: () => back(context),
          trailing: 'Tháng 08',
        ),
        padding: const EdgeInsets.fromLTRB(T.pageH, 18, T.pageH, 16),
        body: gap(17, [
          cellGrid(cols: 2, [
            statCell('Phiên tư vấn', '41',
                sub: '18 đặt lịch · 23 tức thì',
                subColor: T.deep,
                valueSize: 27,
                pad: const EdgeInsets.symmetric(horizontal: 13, vertical: 12)),
            statCell('Phiên tính tiền', '31',
                sub: 'Có gọi thoại/video ≥ 1 phút',
                subColor: T.deep,
                valueColor: T.primary,
                valueSize: 27,
                pad: const EdgeInsets.symmetric(horizontal: 13, vertical: 12)),
            statCell('Thu nhập kỳ này', '930',
                unit: 'k',
                sub: '31 phiên × 30.000 đ',
                valueColor: T.primary,
                valueSize: 27,
                pad: const EdgeInsets.symmetric(horizontal: 13, vertical: 12)),
            statCell('Đánh giá TB', '4.9',
                sub: 'Trên 213 lượt',
                valueSize: 27,
                pad: const EdgeInsets.symmetric(horizontal: 13, vertical: 12)),
          ]),
          Column(
            children: [
              const SectionHead('Phiên theo hình thức'),
              KV('Gọi video · tính tiền',
                  Text('19 phiên', style: serif(14)),
                  kColor: T.ink),
              KV('Gọi thoại · tính tiền',
                  Text('12 phiên', style: serif(14)),
                  kColor: T.ink),
              KV('Tin nhắn · không tính tiền',
                  Text('10 phiên', style: serif(14, color: T.n600)),
                  kColor: T.n600),
            ],
          ),
          Column(
            children: [
              const SectionHead('Phiên tính tiền theo ngày'),
              const SizedBox(height: 14),
              barChart(const [
                ('T2', 62.0, T.primary),
                ('T3', 88.0, T.primary),
                ('T4', 44.0, T.tint2),
                ('T5', 104.0, T.primary),
                ('T6', 96.0, T.primary),
                ('T7', 34.0, T.tint2),
                ('CN', 8.0, T.n300),
              ]),
            ],
          ),
          Column(
            children: [
              const SectionHead('Chủ đề tư vấn nhiều nhất'),
              KV('Tương tác thuốc · đa trị liệu',
                  Text('14', style: serif(14, weight: FontWeight.w600)),
                  kColor: T.ink),
              KV('Liều dùng cho người cao tuổi',
                  Text('11', style: serif(14, weight: FontWeight.w600)),
                  kColor: T.ink),
              KV('Tác dụng phụ · dị ứng',
                  Text('9', style: serif(14, weight: FontWeight.w600)),
                  kColor: T.ink),
            ],
          ),
        ]),
        footer: footnote(
            'Mỗi phiên có cuộc gọi thoại/video kết nối từ 1 phút được tính 30.000 đ, gọi lại trong cùng phiên không tính thêm. Tin nhắn không phát sinh thu nhập.'),
      );
}
