// Group C — Duty console (UC 55 On/Off Duty, UC 79 analytics).
// BR-59: a single manual toggle, green on duty and red off duty.
import 'package:flutter/material.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';
import '../design.dart';

/// 11 · Trang chủ · trong ca — duty console, On Duty. Tab **Ca trực**.
class P11OnDuty extends StatelessWidget {
  const P11OnDuty({super.key});

  // ponytail: Expanded — the three stats share the row width like the CSS flex row.
  Widget _inlineStat(String label, Widget value) => Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            microLabel(label, color: T.onInk60, size: 9, track: 0.14),
            const SizedBox(height: 2),
            value,
          ],
        ),
      );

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

  @override
  Widget build(BuildContext context) => PScreen(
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
                          Text('DS. Khoa · đang trong ca',
                              style: serif(23,
                                  weight: FontWeight.w600,
                                  height: 1.06,
                                  color: T.onInk)),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    DutyBadge(true, onTap: () => go(context, 'p13')),
                  ],
                ),
                const SizedBox(height: 13),
                Container(height: 1, color: T.onInk22),
                const SizedBox(height: 11),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _inlineStat('Phiên hôm nay', _big('6')),
                    const SizedBox(width: 18),
                    _inlineStat('Phút tính công', _big('84', unit: ' phút')),
                    const SizedBox(width: 18),
                    _inlineStat(
                        'Thu nhập', _big('42.000', unit: ' đ', color: T.accent)),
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
                const SizedBox(height: 11),
                Btn('Xem yêu cầu tư vấn nhắn tin',
                    pad: 12, size: 13.5, onTap: () => go(context, 'p15')),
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
              _Todo(
                onTap: () => goRoot(context, 'p29'),
                child: RichText(
                  text: TextSpan(
                    style: serif(14),
                    children: [
                      const TextSpan(text: 'Kỳ tháng 07 · '),
                      TextSpan(
                          text: '1.284.000 đ',
                          style: serif(14, weight: FontWeight.w600)),
                      const TextSpan(text: ' — trả ngày 05.08'),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ]),
        footer: Btn.outline('Xem thống kê của tôi', onTap: () => go(context, 'p14')),
      );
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

/// 12 · Trang chủ · ngoài ca — Off Duty (BR-59, red).
class P12OffDuty extends StatelessWidget {
  const P12OffDuty({super.key});
  @override
  Widget build(BuildContext context) => PScreen(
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
                          Text('Ngoài ca trực',
                              style: serif(23,
                                  weight: FontWeight.w600,
                                  height: 1.06,
                                  color: const Color(0xD9F3F2F2))),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    DutyBadge(false, onTap: () => go(context, 'p13')),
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
          Btn('Vào ca',
              bg: T.green,
              pad: 15,
              icon: PhosphorIconsDuotone.broadcast,
              onTap: () => goRoot(context, 'p11')),
          Text(
              'Khung giờ hôm nay: 14:00 — 18:00. Hệ thống chỉ nhắc khi khung giờ bắt đầu — trạng thái không bao giờ tự đổi.',
              style: serif(11.5, color: T.n700, height: 1.5)),
          Btn.outline('Xem lời nhắc vào ca', onTap: () => go(context, 'p45')),
          Btn.outline('Xem yêu cầu tư vấn nhắn tin', onTap: () => go(context, 'p15')),
          Column(
            children: [
              const SectionHead('Hôm qua · tổng kết'),
              const SizedBox(height: 12),
              cellGrid(cols: 2, [
                statCell('Phiên hoàn tất', '9',
                    valueSize: 25,
                    pad: const EdgeInsets.symmetric(horizontal: 13, vertical: 12)),
                statCell('Phút tính công', '112',
                    valueSize: 25,
                    valueColor: T.primary,
                    pad: const EdgeInsets.symmetric(horizontal: 13, vertical: 12)),
                statCell('Thu nhập', '56k',
                    valueSize: 25,
                    valueColor: T.primary,
                    pad: const EdgeInsets.symmetric(horizontal: 13, vertical: 12)),
                statCell('Đánh giá TB', '4.9',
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

/// 13 · Trạng thái trực — the single manual On Duty / Off Duty toggle
/// (UC 55, BR-59). Bottom sheet.
class P13DutyToggle extends StatelessWidget {
  const P13DutyToggle({super.key});

  Widget _option(BuildContext context,
          {required dynamic icon,
          required String title,
          required String desc,
          required String to,
          required Color color,
          bool selected = false}) =>
      GestureDetector(
        onTap: () => goRoot(context, to),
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
  Widget build(BuildContext context) => Scaffold(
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
                          to: 'p11',
                          color: T.green,
                          selected: true),
                      const SizedBox(height: 9),
                      _option(context,
                          icon: PhosphorIconsDuotone.power,
                          title: 'Ngoài ca',
                          desc:
                              'Hiển thị màu đỏ và bị làm mờ ở màn hình bệnh nhân. Không nhận yêu cầu tức thì.',
                          to: 'p12',
                          color: T.red),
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
                      const SizedBox(height: 10),
                      Panel.alert(
                          'Bạn còn 1 phiên đang mở với Nguyễn Thị Lan. Ra ngoài ca không đóng phiên đó — bạn vẫn phải trả lời.'),
                      const SizedBox(height: 14),
                      Btn('Huỷ',
                          bg: Colors.transparent,
                          fg: T.ink,
                          border: T.ink,
                          pad: 12,
                          size: 13.5,
                          onTap: () => back(context)),
                      const SizedBox(height: 10),
                      // ponytail: prototype-only entry so the suspended state
                      // (BR-12) is reachable without an Admin backend.
                      Center(
                        child: LinkBtn('Mô phỏng tài khoản bị tạm ngưng',
                            size: 12,
                            color: T.n700,
                            onTap: () => goRoot(context, 'p49')),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      );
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
            statCell('Phút tính công', '824',
                sub: 'Chỉ thoại và video',
                subColor: T.deep,
                valueColor: T.primary,
                valueSize: 27,
                pad: const EdgeInsets.symmetric(horizontal: 13, vertical: 12)),
            statCell('Thu nhập kỳ này', '412',
                unit: 'k',
                sub: '824 phút × 500 đ',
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
              KV('Gọi video · tính công',
                  Text('19 phiên · 542 phút', style: serif(14)),
                  kColor: T.ink),
              KV('Gọi thoại · tính công',
                  Text('12 phiên · 282 phút', style: serif(14)),
                  kColor: T.ink),
              KV('Tin nhắn · không tính công',
                  Text('10 phiên', style: serif(14, color: T.n600)),
                  kColor: T.n600),
            ],
          ),
          Column(
            children: [
              const SectionHead('Phút tính công theo ngày'),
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
            'Chỉ thời gian kết nối thoại/video được tính công, làm tròn xuống phút trọn vẹn. Tin nhắn và giây lẻ không phát sinh thu nhập.'),
      );
}
