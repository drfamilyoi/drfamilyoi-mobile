// Group G — Reviews & ratings (UC 76, BR-71).
// ponytail: the UC doc has no pharmacist reply to a review, so the old
// reply screen is gone — read-only is the whole use case.
import 'package:flutter/material.dart';
import '../design.dart';

/// 27 · Đánh giá & nhận xét — ratings left by Users, with the aggregate
/// rating and review count (UC 76). Tab **Tôi**.
class P27Reviews extends StatelessWidget {
  const P27Reviews({super.key});

  Widget _histo(String label, double fill, String count, {bool alert = false}) =>
      Padding(
        padding: const EdgeInsets.only(top: 5),
        child: Row(
          children: [
            SizedBox(width: 14, child: Text(label, style: serif(11, color: T.n700))),
            const SizedBox(width: 8),
            Expanded(
              child: Container(
                height: 6,
                color: T.n300,
                child: FractionallySizedBox(
                  alignment: Alignment.centerLeft,
                  widthFactor: fill,
                  child: Container(color: alert ? T.red : T.primary),
                ),
              ),
            ),
            const SizedBox(width: 8),
            Text(count, style: serif(11, color: T.n700)),
          ],
        ),
      );

  Widget _review(String name, int rating, String text, Widget meta,
          {bool first = false, VoidCallback? onTap}) =>
      GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 13),
          decoration: BoxDecoration(
            border: Border(
              top: first ? const BorderSide(color: T.ink) : BorderSide.none,
              bottom: const BorderSide(color: T.n300),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  Expanded(
                      child: Text(name, style: serif(14.5, weight: FontWeight.w600))),
                  Text(stars(rating),
                      style: serif(12, color: rating <= 3 ? T.red : T.primary)),
                ],
              ),
              const SizedBox(height: 6),
              Text(text, style: serif(13.5, height: 1.5, color: T.n900)),
              const SizedBox(height: 7),
              meta,
            ],
          ),
        ),
      );

  @override
  Widget build(BuildContext context) => PScreen(
        bottom: const PharmTabBar(active: 'p07'),
        top: PharmTopBar(
          kicker: 'Reviews · UC-PHAR-09',
          title: 'Đánh giá từ bệnh nhân',
          back: true,
          onBack: () => back(context),
          trailing: '213',
        ),
        body: gap(15, [
          Container(
            padding: const EdgeInsets.only(bottom: 14),
            decoration:
                const BoxDecoration(border: Border(bottom: BorderSide(color: T.ink))),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('4.9',
                        style: serif(46,
                            weight: FontWeight.w600, height: 0.9, color: T.primary)),
                    const SizedBox(height: 5),
                    microLabel('213 đánh giá', size: 11, track: 0.1),
                  ],
                ),
                const SizedBox(width: 20),
                Expanded(
                  child: Column(
                    children: [
                      _histo('5', 0.91, '194'),
                      _histo('4', 0.06, '13'),
                      _histo('3', 0.02, '4'),
                      _histo('≤2', 0.01, '2', alert: true),
                    ],
                  ),
                ),
              ],
            ),
          ),
          chips(const [
            Chip2('Tất cả', bg: T.primary, fg: T.ground, size: 11.5),
            Chip2('Chưa trả lời · 2', size: 11.5),
            Chip2('Dưới 4★', size: 11.5),
          ]),
          Column(
            children: [
              _review(
                  'Nguyễn T. L. · #2846',
                  5,
                  'Dược sĩ giải thích rất dễ hiểu, còn dặn tôi cách đứng lên chậm. Tôi bớt lo hẳn.',
                  Row(children: [
                    const Pill('Gọi video · 31 phút'),
                    const SizedBox(width: 8),
                    Text('Hôm nay', style: serif(11, color: T.n700)),
                  ]),
                  first: true,
                  onTap: () => go(context, 'p34')),
              _review(
                  'Phạm Đ. H. · #2845',
                  5,
                  'Trả lời nhanh, đúng lúc tôi đang bỏ bữa và không biết có tiêm insulin không.',
                  Text('Hôm qua · gọi thoại · 18 phút',
                      style: serif(11, color: T.n700))),
              _review(
                  'Vũ H. N. · #2812',
                  3,
                  'Tư vấn đúng nhưng tôi phải chờ hơi lâu mới có người nhận ca.',
                  Row(children: [
                    const Pill.alert('Chưa trả lời'),
                    const SizedBox(width: 8),
                    Text('3 ngày trước', style: serif(11, color: T.n700)),
                  ])),
            ],
          ),
        ]),
        footer: footnote(
            'Bệnh nhân chỉ đánh giá được sau khi phiên đã Hoàn tất. Mỗi lượt đánh giá cập nhật ngay điểm trung bình và tổng số nhận xét hiển thị với bệnh nhân khác.'),
      );
}
