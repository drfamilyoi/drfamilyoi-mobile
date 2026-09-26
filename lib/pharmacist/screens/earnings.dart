// Group H — Earnings & payout (UC 78 · 90, BR-75…BR-81).
// There is no wallet and no balance: Admin transfers manually on the 5th for
// the previous calendar month. Voice/video only, 500 đ per whole minute.
import 'package:flutter/material.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';
import '../design.dart';

/// 29 · Thu nhập & thanh toán — earnings and payout status (UC 78). Tab **Thu nhập**.
class P29Earnings extends StatelessWidget {
  const P29Earnings({super.key});

  Widget _headStat(String label, String value, {Color color = T.onInk}) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          microLabel(label, color: T.onInk60, size: 9, track: 0.14),
          const SizedBox(height: 2),
          Text(value,
              style: serif(17, weight: FontWeight.w600, color: color, tabular: true)),
        ],
      );

  @override
  Widget build(BuildContext context) => PScreen(
        bottom: const PharmTabBar(active: 'p29'),
        top: InkHeader(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(T.pageH, 9, T.pageH, 15),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: microLabel('Kỳ thanh toán · tháng 07',
                          color: T.accent, size: 10, track: 0.19),
                    ),
                    const Pill('Chờ trả', bg: T.accent, fg: T.deep),
                  ],
                ),
                const SizedBox(height: 9),
                Text('Sẽ được trả ngày 05.08', style: serif(11.5, color: T.onInk70)),
                const SizedBox(height: 2),
                RichText(
                  text: TextSpan(
                    text: '1.284.000 ',
                    style: serif(38,
                        weight: FontWeight.w600,
                        height: 1.05,
                        spacing: -0.76,
                        color: T.onInk,
                        tabular: true),
                    children: [
                      TextSpan(text: 'đ', style: serif(17, color: T.onInk60)),
                    ],
                  ),
                ),
                const SizedBox(height: 13),
                Container(height: 1, color: T.onInk22),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(child: _headStat('Phút tính công', '2.568 ph')),
                    const SizedBox(width: 16),
                    Expanded(
                        child: _headStat('Tháng 08 đang chạy', '412.000 đ',
                            color: T.accent)),
                  ],
                ),
              ],
            ),
          ),
        ),
        body: gap(15, [
          Panel('',
              icon: PhosphorIconsDuotone.info,
              child: RichText(
                text: TextSpan(
                  style: serif(12, height: 1.5, color: T.deep),
                  children: [
                    const TextSpan(text: 'Mỗi cuộc gọi thoại/video được tính '),
                    TextSpan(
                        text: '500 đ cho mỗi phút kết nối trọn vẹn',
                        style: serif(12,
                            weight: FontWeight.w600, height: 1.5, color: T.deep)),
                    const TextSpan(
                        text:
                            '. Số giây lẻ bị bỏ. Tư vấn bằng tin nhắn không phát sinh thu nhập.'),
                  ],
                ),
              )),
          Column(
            children: [
              const SectionHead('Kỳ tháng 07 · cách tính'),
              KV('Gọi video · 34 cuộc', money('1.842 phút')),
              KV('Gọi thoại · 19 cuộc', money('726 phút')),
              KV('Tin nhắn · 61 phiên', money('0 đ', color: T.n600)),
              KV('Phút tính công × 500 đ', money('2.568 × 500')),
              KV.total('Phải trả kỳ này',
                  money('1.284.000 đ', color: T.primary, size: 16, w: FontWeight.w600)),
            ],
          ),
          Column(
            children: [
              const SectionHead('Phút tính công 6 tháng'),
              const SizedBox(height: 14),
              barChart(const [
                ('02', 46.0, T.tint2),
                ('03', 58.0, T.tint2),
                ('04', 71.0, T.tint2),
                ('05', 64.0, T.tint2),
                ('06', 88.0, T.tint2),
                ('07', 104.0, T.primary),
              ], height: 118, activeLabel: T.ink),
            ],
          ),
          Column(
            children: [
              const SectionHead('Đi tới'),
              NavRow('Lịch sử thanh toán', onTap: () => go(context, 'p30')),
              NavRow('Thông tin nhận thanh toán', onTap: () => go(context, 'p32')),
              NavRow('Cuộc gọi tính công tháng 07',
                  onTap: () => go(context, 'p33')),
            ],
          ),
        ]),
        footer: footnote(
            'Admin chuyển khoản thủ công vào ngày 05 hằng tháng cho các cuộc gọi hoàn tất trong tháng trước. Chưa ghi nhận đúng hạn thì kỳ đó chuyển sang Quá hạn.'),
      );
}

/// 30 · Lịch sử thanh toán — payout periods (UC 90, BR-80).
class P30PayoutHistory extends StatelessWidget {
  const P30PayoutHistory({super.key});

  Widget _period(BuildContext context, String period, String minutes, String amount,
          String status, String paid,
          {VoidCallback? onTap}) =>
      GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 12),
          decoration:
              const BoxDecoration(border: Border(bottom: BorderSide(color: T.n300))),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                            child: Text(period,
                                overflow: TextOverflow.ellipsis,
                                style: serif(14.5, weight: FontWeight.w600))),
                        const SizedBox(width: 8),
                        payoutPill(status),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text('$minutes · $paid', style: serif(11.5, color: T.n700)),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              money(amount,
                  size: 15,
                  w: FontWeight.w600,
                  color: status == 'Quá hạn' ? T.red : T.ink),
            ],
          ),
        ),
      );

  @override
  Widget build(BuildContext context) => PScreen(
        bottom: const PharmTabBar(active: 'p29'),
        top: PharmTopBar(
          kicker: 'Payout history · UC 90',
          title: 'Lịch sử thanh toán',
          back: true,
          onBack: () => back(context),
          trailing: '2026',
        ),
        body: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            chips(const [
              Chip2('Tất cả', bg: T.primary, fg: T.ground, size: 11.5),
              Chip2('Chờ trả', size: 11.5),
              Chip2('Đã trả', size: 11.5),
              Chip2('Quá hạn', size: 11.5),
            ]),
            const SizedBox(height: 14),
            const SectionHead('Kỳ thanh toán'),
            _period(context, 'Tháng 07.2026', '2.568 phút', '1.284.000 đ', 'Chờ trả',
                'đến hạn 05.08',
                onTap: () => go(context, 'p33')),
            _period(context, 'Tháng 06.2026', '2.204 phút', '1.102.000 đ', 'Đã trả',
                'trả 05.07 · #PO-2606',
                onTap: () => go(context, 'p33')),
            _period(context, 'Tháng 05.2026', '1.612 phút', '806.000 đ', 'Quá hạn',
                'đến hạn 05.06 · chưa ghi nhận',
                onTap: () => go(context, 'p33')),
            _period(context, 'Tháng 04.2026', '1.778 phút', '889.000 đ', 'Đã trả',
                'trả 05.05 · #PO-2604',
                onTap: () => go(context, 'p33')),
            const SizedBox(height: 16),
            cellGrid(cols: 2, [
              statCell('Tổng đã nhận', '3.9',
                  unit: ' tr',
                  sub: 'Từ 01.2026',
                  valueColor: T.primary,
                  pad: const EdgeInsets.symmetric(horizontal: 13, vertical: 12)),
              statCell('Đang chờ', '2.09',
                  unit: ' tr',
                  sub: '2 kỳ chưa ghi nhận',
                  subColor: T.redDeep,
                  pad: const EdgeInsets.symmetric(horizontal: 13, vertical: 12)),
            ]),
          ],
        ),
        footer: footnote(
            'Kỳ Quá hạn hiển thị màu đỏ và nhắc Admin mỗi ngày cho tới khi được ghi nhận là Đã trả. Chênh lệch gửi qua mục Khiếu nại kèm mã kỳ.'),
      );
}

/// 31 · Chi tiết cuộc gọi tính công — one payable call record (BR-81).
class P31CallRecord extends StatelessWidget {
  const P31CallRecord({super.key});
  @override
  Widget build(BuildContext context) => PScreen(
        top: PharmTopBar(
          kicker: 'Call record · BR-81',
          title: 'Cuộc gọi #C-2846',
          back: true,
          onBack: () => back(context),
        ),
        bottom: const HomePill(),
        body: gap(16, [
          Container(
            padding: const EdgeInsets.only(bottom: 14),
            decoration:
                const BoxDecoration(border: Border(bottom: BorderSide(color: T.ink))),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      microLabel('Cuộc gọi này tính công', size: 11, track: 0.1),
                      const SizedBox(height: 3),
                      RichText(
                        text: TextSpan(
                          text: '15.500 ',
                          style: serif(34,
                              weight: FontWeight.w600,
                              height: 1.05,
                              color: T.primary,
                              tabular: true),
                          children: [
                            TextSpan(text: 'đ', style: serif(15, color: T.n700)),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const Pill('Vào kỳ 07'),
              ],
            ),
          ),
          Column(
            children: [
              const SectionHead('Cách tính'),
              KV('Bắt đầu kết nối', money('12.07.2026 · 09:41:06')),
              KV('Kết thúc kết nối', money('12.07.2026 · 10:12:31')),
              KV('Thời lượng đo được', money('31 phút 25 giây')),
              KV('Phút trọn vẹn tính công', money('31 phút')),
              KV('Đơn giá', money('500 đ / phút')),
              KV.total('Thành tiền',
                  money('15.500 đ', color: T.primary, size: 16, w: FontWeight.w600)),
              const SizedBox(height: 8),
              Text(
                  '25 giây lẻ bị bỏ. Một cuộc gọi ngắn hơn một phút được tính 0 đ.',
                  style: serif(11.5, height: 1.5, color: T.n700)),
            ],
          ),
          Column(
            children: [
              const SectionHead('Phiên tư vấn'),
              KV('Bệnh nhân', Text('Nguyễn T. L. · 68', style: serif(14))),
              KV('Hình thức', Text('Gọi video · đặt lịch', style: serif(14))),
              KV('Đánh giá', Text(stars(5), style: serif(14, color: T.primary))),
            ],
          ),
          Panel.neutral(
              'Tin nhắn trong cùng phiên không được tính công. Chỉ thời gian kết nối thoại/video mới phát sinh thu nhập.'),
        ]),
        footer: Btn.outline('Xem kỳ tháng 07', onTap: () => go(context, 'p33')),
      );
}
