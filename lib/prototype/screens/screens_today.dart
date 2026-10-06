// Group D — Hôm nay & Theo dõi (screens 14–17).
import 'package:flutter/material.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';
import '../../features/rx/medication_tasks.dart';
import '../design.dart';

// 14 · Trang chủ · Timeline (Today). App home. Tab: Hôm nay.
class S14 extends StatelessWidget {
  const S14({super.key});

  Widget _dose(BuildContext context, String time, String name, String meta, {int state = 0}) {
    // state: 0 taken, 1 due (highlight), 2 upcoming
    final due = state == 1;
    Widget right;
    if (state == 0) {
      right = Row(mainAxisSize: MainAxisSize.min, children: [
        PhosphorIcon(PhosphorIconsDuotone.checkCircle, size: 18, color: T.green),
        const SizedBox(width: 6),
        Text('Đã uống', style: serif(12.5, color: T.green, weight: FontWeight.w600)),
      ]);
    } else if (state == 1) {
      right = GestureDetector(
        onTap: () => showS15(context, drugName: name, time: time, dose: meta),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          decoration: BoxDecoration(color: T.green, borderRadius: BorderRadius.circular(2)),
          child: Text('Đã uống', style: serif(12.5, weight: FontWeight.w600, color: T.ground)),
        ),
      );
    } else {
      right = Text('Chưa đến', style: serif(12.5, color: T.n500));
    }
    final row = Container(
      padding: EdgeInsets.fromLTRB(due ? T.pageH : 0, 12, due ? T.pageH : 0, 12),
      decoration: BoxDecoration(
        color: due ? T.greenTint : null,
        border: Border(bottom: BorderSide(color: due ? T.ink : T.n300, width: 1)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 46,
            child: Text(time, style: serif(14, weight: FontWeight.w600, color: due ? T.green : T.n700, spacing: 0.2)),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(name, style: serif(15, weight: FontWeight.w600)),
                const SizedBox(height: 2),
                Text(meta, style: serif(12, color: T.n700)),
              ],
            ),
          ),
          const SizedBox(width: 8),
          right,
        ],
      ),
    );
    return due ? bleed(context, row) : row;
  }

  @override
  Widget build(BuildContext context) {
    return Screen(
      tab: 's14',
      masthead: const Masthead(kicker: 'HÔM NAY · THỨ BA 04.08', title: 'Chào bà Lan', trailing: '6/8 LIỀU'),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          GestureDetector(
            onTap: () => go(context, 's23'),
            child: Panel(
              bg: T.redTint,
              border: T.red,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(children: [
                    Expanded(child: microLabel('CẢNH BÁO XUNG ĐỘT · UC-46', color: T.red)),
                    PhosphorIcon(PhosphorIconsDuotone.arrowRight, size: 18, color: T.red),
                  ]),
                  const SizedBox(height: 6),
                  Text('Amoxicillin vừa thêm có thể xung đột với dị ứng Penicillin của bạn.',
                      style: serif(13.5, color: T.redDeep, height: 1.45)),
                ],
              ),
            ),
          ),
          const SectionLabel('TIMELINE HÔM NAY', trailing: null),
          Row(children: [
            Text('75% tuân thủ', style: serif(13, weight: FontWeight.w600, color: T.green)),
          ]),
          const SizedBox(height: 8),
          Stack(children: [
            Container(height: 3, color: T.n300),
            FractionallySizedBox(widthFactor: 0.75, child: Container(height: 3, color: T.green)),
          ]),
          const SizedBox(height: 8),
          _dose(context, '07:00', 'Metformin 500mg', '1 viên · sau ăn sáng', state: 0),
          _dose(context, '07:00', 'Amlodipine 5mg', '1 viên · sau ăn sáng', state: 0),
          _dose(context, '12:00', 'Insulin Mixtard', '10 UI · trước ăn trưa', state: 1),
          _dose(context, '19:00', 'Metformin 500mg', '1 viên · sau ăn tối', state: 2),
          _dose(context, '21:00', 'Atorvastatin 20mg', '1 viên · trước khi ngủ', state: 2),
          const InkRule(top: 20, bottom: 4),
          HairlineRow(
            leading: PhosphorIcon(PhosphorIconsDuotone.heartbeat, size: 22, color: T.green),
            title: 'Ghi chỉ số hôm nay',
            subtitle: 'Huyết áp · đường huyết — chưa ghi hôm nay',
            chevron: true,
            onTap: () => go(context, 's40'),
          ),
          const SizedBox(height: 16),
          GestureDetector(
            onTap: () => go(context, 's17'),
            child: Row(children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    microLabel('MẸO HÔM NAY · UC-42', color: T.green),
                    const SizedBox(height: 6),
                    Text('Uống Metformin cùng bữa ăn để giảm khó chịu dạ dày',
                        style: serif(17, weight: FontWeight.w600, height: 1.2)),
                  ],
                ),
              ),
              PhosphorIcon(PhosphorIconsDuotone.arrowRight, size: 18, color: T.green),
            ]),
          ),
        ],
      ),
    );
  }
}

// 15 · Ghi nhận đã uống — bottom sheet over scrim.
void showS15(BuildContext context, {String drugName = 'Insulin Mixtard', String time = '12:00', String dose = '10 UI'}) {
  // 🐴 ponytail: automatically trigger dose record when user taps 'Đã uống'
  MedicationTasks.markDoseTaken('', '', drugName, 10, doseQuantity: 1).ignore();
  Navigator.of(context).push(
    PageRouteBuilder(
      opaque: false,
      barrierColor: T.scrim,
      pageBuilder: (_, _, _) => S15(drugName: drugName, time: time, dose: dose),
    ),
  );
}

class S15 extends StatelessWidget {
  final String drugName;
  final String time;
  final String dose;
  const S15({super.key, this.drugName = 'Insulin Mixtard', this.time = '12:00', this.dose = '10 UI'});

  Widget _row(String k, String v, {Color color = T.ink}) => Container(
        padding: const EdgeInsets.symmetric(vertical: 12),
        decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: T.n300, width: 1))),
        child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          Text(k, style: serif(13, color: T.n700)),
          Text(v, style: serif(14, weight: FontWeight.w600, color: color)),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: Column(
        children: [
          Expanded(child: GestureDetector(onTap: () => go(context, 's14'), behavior: HitTestBehavior.opaque, child: Container())),
          Container(
            width: double.infinity,
            decoration: const BoxDecoration(color: T.ground, border: Border(top: BorderSide(color: T.green, width: 4))),
            padding: const EdgeInsets.fromLTRB(T.pageH, 12, T.pageH, 28),
            child: SafeArea(
              top: false,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(child: Container(width: 46, height: 4, decoration: BoxDecoration(color: T.n300, borderRadius: BorderRadius.circular(2)))),
                  const SizedBox(height: 20),
                  Center(child: Container(width: 56, height: 56, decoration: const BoxDecoration(color: T.green, shape: BoxShape.circle), child: PhosphorIcon(PhosphorIconsDuotone.checkCircle, size: 32, color: T.ground))),
                  const SizedBox(height: 16),
                  Center(child: microLabel('ĐÃ GHI NHẬN LIỀU · UC-36', color: T.green)),
                  const SizedBox(height: 8),
                  Center(child: Text('Đã ghi nhận liều $drugName', textAlign: TextAlign.center, style: serif(24, weight: FontWeight.w600, height: 1.2))),
                  const SizedBox(height: 20),
                  _row('Liều', dose),
                  _row('Giờ theo lịch', time),
                  _row('Ghi nhận lúc', '${DateTime.now().hour.toString().padLeft(2, '0')}:${DateTime.now().minute.toString().padLeft(2, '0')} · đúng giờ', color: T.green),
                  _row('Đồng bộ', 'Đã lưu offline · tự động sync', color: T.n700),
                  const SizedBox(height: 12),
                  Text('Chủ nhóm gia đình sẽ thấy cập nhật này trong vài giây (UC-26).', style: serif(12, color: T.n600, height: 1.45)),
                  const SizedBox(height: 20),
                  PrimaryButton('Xong', onTap: () => go(context, 's14')),
                  const SizedBox(height: 6),
                  Center(child: GestureDetector(onTap: () => go(context, 's14'), child: Text('Bỏ qua liều này', style: serif(13, color: T.red, decoration: TextDecoration.underline)))),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// 16 · Tổng quan nhóm gia đình (UC-26 lịch thuốc gộp, UC-27 tuân thủ, UC-39 cảnh báo bỏ liều). Tab: Hôm nay.
class S16 extends StatelessWidget {
  const S16({super.key});
  @override
  Widget build(BuildContext context) {
    Widget dose(String time, String name, String state, Color color) => Container(
          padding: const EdgeInsets.symmetric(vertical: 12),
          decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: T.n300, width: 1))),
          child: Row(children: [
            SizedBox(width: 46, child: Text(time, style: serif(14, weight: FontWeight.w600, color: T.n700))),
            const SizedBox(width: 8),
            Expanded(child: Text(name, style: serif(15, weight: FontWeight.w600))),
            Text(state, style: serif(12.5, weight: FontWeight.w600, color: color)),
          ]),
        );
    // 7-day adherence bars
    final days = ['T2', 'T3', 'T4', 'T5', 'T6', 'T7', 'CN'];
    final colors = [T.green, T.green, T.red, T.green, T.green, T.green, T.greenMid2];
    return Screen(
      tab: 's14',
      masthead: const Masthead(kicker: 'NHÓM · UC-26/27', title: 'Tổng quan nhóm'),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Segmented(const ['Của tôi', 'Nhóm gia đình'], selected: 1, onTap: (i) { if (i == 0) goRoot(context, 's14'); }),
          const SizedBox(height: 16),
          GestureDetector(
            onTap: () {},
            child: Container(
              padding: const EdgeInsets.only(bottom: 12),
              decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: T.ink, width: 1))),
              child: Row(children: [
                const Avatar('NL', size: 44),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Bà Nguyễn Thị Lan', style: serif(15.5, weight: FontWeight.w600)),
                      const SizedBox(height: 2),
                      Text('Mẹ · 68 tuổi · ĐTĐ type 2, THA', style: serif(12, color: T.n700)),
                    ],
                  ),
                ),
                PhosphorIcon(PhosphorIconsDuotone.caretDown, size: 18, color: T.n500),
              ]),
            ),
          ),
          const SizedBox(height: 16),
          GestureDetector(
            onTap: () => go(context, 's25'),
            child: Panel(
              bg: T.redTint,
              border: T.red,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  microLabel('PUSH FCM · 12:34', color: T.red),
                  const SizedBox(height: 6),
                  Text('Thành viên chưa xác nhận Insulin Mixtard — trễ 34 phút.', style: serif(13.5, color: T.redDeep, height: 1.45)),
                ],
              ),
            ),
          ),
          const SectionLabel('TUÂN THỦ 7 NGÀY'),
          SizedBox(
            height: 84,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                for (var i = 0; i < 7; i++)
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        Container(height: 40 + (i % 3) * 8, margin: const EdgeInsets.symmetric(horizontal: 5), color: colors[i]),
                        const SizedBox(height: 6),
                        Text(days[i], style: serif(10.5, weight: i == 6 ? FontWeight.w700 : FontWeight.w400, color: i == 6 ? T.green : T.n600)),
                      ],
                    ),
                  ),
              ],
            ),
          ),
          const SectionLabel('LIỀU HÔM NAY'),
          dose('07:00', 'Metformin 500mg', 'Đã uống', T.green),
          dose('12:00', 'Insulin Mixtard', 'Bỏ liều', T.red),
          dose('19:00', 'Metformin 500mg', 'Chưa đến', T.n500),
          const SizedBox(height: 20),
          SecondaryButton('Xem tuân thủ chi tiết', onTap: () => go(context, 's13')),
        ],
      ),
    );
  }
}

// 17 · Mẹo hôm nay (Daily tip).
class S17 extends StatelessWidget {
  const S17({super.key});
  @override
  Widget build(BuildContext context) {
    return Screen(
      masthead: Masthead(kicker: 'MẸO HÔM NAY · UC-42', title: 'Mẹo hôm nay', back: true, onBack: () => go(context, 's14')),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Text('04.08.2026', style: serif(11.5, color: T.n600)),
            const SizedBox(width: 10),
            microLabel('· ĐÁI THÁO ĐƯỜNG', color: T.green, size: 10),
          ]),
          const SizedBox(height: 12),
          Text('Uống Metformin cùng bữa ăn để giảm khó chịu dạ dày',
              style: serif(29, weight: FontWeight.w600, height: 1.06, spacing: -0.4)),
          const SizedBox(height: 16),
          Container(
            height: 150,
            decoration: const BoxDecoration(color: T.surface),
            child: Center(child: PhosphorIcon(PhosphorIconsDuotone.images, size: 40, color: T.n400)),
          ),
          const SizedBox(height: 16),
          Text('Metformin là thuốc nền cho đái tháo đường type 2. Tác dụng phụ thường gặp nhất là rối loạn tiêu hóa, và phần lớn có thể tránh được bằng cách uống thuốc ngay sau bữa ăn.',
              style: serif(14.5, color: T.n900, height: 1.6)),
          const SizedBox(height: 12),
          RichText(
            text: TextSpan(style: serif(14.5, color: T.n900, height: 1.6), children: [
              const TextSpan(text: 'Nếu vẫn thấy khó chịu, '),
              TextSpan(text: 'đừng tự ý ngưng thuốc', style: serif(14.5, color: T.n900, height: 1.6, italic: true, weight: FontWeight.w600)),
              const TextSpan(text: ' — hãy hỏi dược sĩ về dạng phóng thích chậm.'),
            ]),
          ),
          const InkRule(top: 20, bottom: 10),
          Text('Nguồn: Dược thư Quốc gia · Nội dung tham khảo, không thay tư vấn y tế.', style: serif(11, color: T.n600, height: 1.45)),
          const SizedBox(height: 20),
          PrimaryButton('Hỏi trợ lý AI về thuốc này', onTap: () => go(context, 's28')),
        ],
      ),
    );
  }
}
