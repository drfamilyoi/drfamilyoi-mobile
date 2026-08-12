// Group H — Tư vấn dược sĩ (screens 31–35).
import 'package:flutter/material.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import '../design.dart';

// 31 · Gặp dược sĩ (Book pharmacist).
class S31 extends StatelessWidget {
  const S31({super.key});

  Widget _pharm(BuildContext c, String initials, String name, String spec, String rating, String price, {bool busy = false}) => Opacity(
        opacity: busy ? 0.55 : 1,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 12),
          decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: T.n300, width: 1))),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Stack(children: [
                Avatar(initials, size: 44),
                Positioned(right: 0, bottom: 0, child: Container(width: 10, height: 10, decoration: BoxDecoration(color: busy ? T.n500 : T.green, shape: BoxShape.circle, border: Border.all(color: T.ground, width: 1.5)))),
              ]),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(name, style: serif(15.5, weight: FontWeight.w600)),
                    const SizedBox(height: 2),
                    Text(spec, style: serif(12, color: T.n700)),
                    const SizedBox(height: 4),
                    Text(rating, style: serif(12, color: T.green)),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                Text(price, style: serif(15, weight: FontWeight.w600)),
                const SizedBox(height: 2),
                Text('/15 phút', style: serif(11, color: T.n600)),
              ]),
            ],
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    return Screen(
      masthead: Masthead(kicker: 'BOOK · DFOI-16', title: 'Gặp dược sĩ', back: true, onBack: () => go(context, 's14')),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Segmented(const ['Tư vấn ngay', 'Đặt lịch sau'], selected: 0),
          const SectionLabel('CHỦ ĐỀ'),
          Wrap(spacing: 10, runSpacing: 10, children: [
            Chip2('Xung đột dị ứng', selected: true),
            Chip2('Giải thích đơn'),
            Chip2('Liều dùng'),
            Chip2('Khác'),
          ]),
          const SectionLabel('4 DƯỢC SĨ ĐANG TRỰC', color: T.green),
          const InkRule(bottom: 4),
          _pharm(context, 'HM', 'DS. Hoàng Mai', 'Dược lâm sàng · 8 năm', '★ 4.9 · 312 ca · trả lời ~2 phút', '50.000₫'),
          _pharm(context, 'LT', 'DS. Lê Tuấn', 'Dược cộng đồng · 5 năm', '★ 4.8 · 210 ca · trả lời ~3 phút', '45.000₫'),
          _pharm(context, 'PV', 'DS. Phạm Vy', 'Dược lâm sàng · 6 năm', '★ 4.9 · 188 ca · đang bận', '50.000₫', busy: true),
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.symmetric(vertical: 10),
            decoration: const BoxDecoration(border: Border(top: BorderSide(color: T.n300, width: 1))),
            child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
              Text('Số dư ví', style: serif(13, color: T.n700)),
              Text('320.000₫', style: serif(14.5, weight: FontWeight.w600)),
            ]),
          ),
          const SizedBox(height: 12),
          PrimaryButton('Yêu cầu tư vấn · 50.000₫', onTap: () => go(context, 's32')),
        ],
      ),
    );
  }
}

// 32 · Đang ghép ca (Matching).
class S32 extends StatelessWidget {
  const S32({super.key});
  @override
  Widget build(BuildContext context) {
    Widget ring(double size, Color color) => Container(
          width: size,
          height: size,
          decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: color, width: 1)),
        );
    Widget check(IconData icon, String text, {bool spin = false}) => Container(
          padding: const EdgeInsets.symmetric(vertical: 12),
          decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: T.n300, width: 1))),
          child: Row(children: [
            Icon(icon, size: 20, color: spin ? T.n500 : T.green),
            const SizedBox(width: 12),
            Expanded(child: Text(text, style: serif(14, height: 1.4))),
          ]),
        );
    return Screen(
      masthead: Masthead(kicker: 'MATCHING', title: 'Đang ghép ca', back: true, onBack: () => go(context, 's31')),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SizedBox(height: 20),
          Center(
            child: SizedBox(
              width: 180,
              height: 180,
              child: Stack(alignment: Alignment.center, children: [
                ring(180, T.greenMid3),
                ring(130, T.greenMid2),
                ring(90, T.greenMid),
                Container(width: 66, height: 66, decoration: const BoxDecoration(color: T.green, shape: BoxShape.circle), child: Icon(PhosphorIconsDuotone.firstAidKit, size: 30, color: T.ground)),
              ]),
            ),
          ),
          const SizedBox(height: 28),
          Center(child: microLabel('ĐANG GHÉP CA', color: T.green)),
          const SizedBox(height: 10),
          Center(child: Text('Đang tìm dược sĩ phù hợp…', style: serif(22, weight: FontWeight.w600))),
          const SizedBox(height: 8),
          Center(child: Text('00:12', style: serif(15, color: T.n600, spacing: 0.5))),
          const SizedBox(height: 24),
          check(PhosphorIconsDuotone.checkCircle, 'Đã tạm giữ 50.000₫ trong ví'),
          check(PhosphorIconsDuotone.checkCircle, 'Đã đính kèm đơn thuốc + hồ sơ dị ứng'),
          check(PhosphorIconsDuotone.circleNotch, 'Đang chờ dược sĩ chấp nhận…', spin: true),
          const SizedBox(height: 20),
          PrimaryButton('Vào phòng chat', onTap: () => go(context, 's33')),
          const SizedBox(height: 6),
          Center(child: GestureDetector(onTap: () => go(context, 's31'), child: Text('Huỷ yêu cầu & hoàn tiền', style: serif(13, color: T.red, decoration: TextDecoration.underline)))),
        ],
      ),
    );
  }
}

// 33 · Chat real-time (Live chat) — custom masthead.
class S33 extends StatelessWidget {
  const S33({super.key});

  Widget _incoming(Widget child) => Align(alignment: Alignment.centerLeft, child: Container(constraints: const BoxConstraints(maxWidth: 290), padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10), decoration: BoxDecoration(color: T.surface, borderRadius: BorderRadius.circular(2)), child: child));
  Widget _outgoing(String t) => Align(alignment: Alignment.centerRight, child: Container(constraints: const BoxConstraints(maxWidth: 290), padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10), decoration: BoxDecoration(color: T.green, borderRadius: BorderRadius.circular(2)), child: Text(t, style: serif(14, color: T.ground, height: 1.5))));

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: T.ground,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            const StatusBar(),
            Container(height: 4, color: T.ink),
            Padding(
              padding: const EdgeInsets.fromLTRB(T.pageH, 10, T.pageH, 12),
              child: Row(children: [
                GestureDetector(onTap: () => go(context, 's31'), child: Icon(PhosphorIconsDuotone.arrowLeft, size: 22)),
                const SizedBox(width: 12),
                Stack(children: [
                  const Avatar('HM', size: 34),
                  Positioned(right: 0, bottom: 0, child: Container(width: 9, height: 9, decoration: BoxDecoration(color: T.green, shape: BoxShape.circle, border: Border.all(color: T.ground, width: 1.5)))),
                ]),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('DS. Hoàng Mai', style: serif(15.5, weight: FontWeight.w600)),
                    Text('Đang trực · còn 11:42', style: serif(11.5, color: T.green)),
                  ]),
                ),
                GestureDetector(
                  onTap: () => go(context, 's34'),
                  child: Container(width: 34, height: 34, decoration: const BoxDecoration(color: T.green, shape: BoxShape.circle), child: Icon(PhosphorIconsDuotone.videoCamera, size: 18, color: T.ground)),
                ),
              ]),
            ),
            Container(height: 1, color: T.ink),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(T.pageH, 16, T.pageH, 16),
                children: [
                  Center(child: Text('Hôm nay · 12:34', style: serif(11, color: T.n600))),
                  const SizedBox(height: 12),
                  _incoming(Text('Chào bà Lan, em đã xem đơn và hồ sơ dị ứng của bà.', style: serif(14, height: 1.5))),
                  const SizedBox(height: 11),
                  _outgoing('Tôi lo về Amoxicillin ạ.'),
                  const SizedBox(height: 11),
                  Align(alignment: Alignment.centerRight, child: Container(padding: const EdgeInsets.all(12), decoration: BoxDecoration(border: Border.all(color: T.ink, width: 1), borderRadius: BorderRadius.circular(2)), child: Row(mainAxisSize: MainAxisSize.min, children: [
                    Icon(PhosphorIconsDuotone.fileText, size: 18, color: T.green),
                    const SizedBox(width: 8),
                    Text('don-thuoc-02-08.pdf · 240 KB', style: serif(12.5)),
                  ]))),
                  const SizedBox(height: 11),
                  _incoming(Text('Bà nên đổi sang Azithromycin — không thuộc nhóm Penicillin. Em sẽ ghi chú vào hồ sơ.', style: serif(14, height: 1.5, weight: FontWeight.w600))),
                  const SizedBox(height: 11),
                  Align(alignment: Alignment.centerLeft, child: Container(constraints: const BoxConstraints(maxWidth: 290), decoration: const BoxDecoration(color: T.greenTint, border: Border(left: BorderSide(color: T.green, width: 3))), padding: const EdgeInsets.all(12), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    microLabel('GHI CHÚ HỒ SƠ', color: T.green, size: 9.5),
                    const SizedBox(height: 6),
                    Text('Dược sĩ ghi chú: tránh nhóm beta-lactam.', style: serif(13.5, height: 1.45)),
                  ]))),
                  const SizedBox(height: 11),
                  Text('DS. Hoàng Mai đang nhập…', style: serif(12, color: T.n500, italic: true)),
                ],
              ),
            ),
            Container(
              decoration: const BoxDecoration(border: Border(top: BorderSide(color: T.ink, width: 1))),
              padding: const EdgeInsets.fromLTRB(T.pageH, 10, T.pageH, 10),
              child: SafeArea(
                top: false,
                child: Row(children: [
                  Icon(PhosphorIconsDuotone.paperclip, size: 22, color: T.n600),
                  const SizedBox(width: 10),
                  Expanded(child: Container(padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10), decoration: BoxDecoration(border: Border.all(color: T.n400, width: 1), borderRadius: BorderRadius.circular(2)), child: Text('Nhắn tin…', style: serif(14, color: T.n500)))),
                  const SizedBox(width: 10),
                  GestureDetector(
                    onTap: () => go(context, 's35'),
                    child: Container(padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10), decoration: BoxDecoration(border: Border.all(color: T.red, width: 1), borderRadius: BorderRadius.circular(2)), child: Text('KẾT THÚC', style: serif(12, weight: FontWeight.w600, color: T.red, spacing: 0.6))),
                  ),
                ]),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// 34 · Gọi video (Telehealth call) — dark full-bleed.
class S34 extends StatelessWidget {
  const S34({super.key});
  Widget _ctrl(IconData icon, double size, Color color, bool filled, VoidCallback onTap) => GestureDetector(
        onTap: onTap,
        child: Container(width: size, height: size, decoration: BoxDecoration(color: filled ? color : const Color(0x22FFFFFF), shape: BoxShape.circle), child: Icon(icon, size: size * 0.4, color: T.ground)),
      );
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: T.dark2,
      body: Stack(children: [
        Center(child: microLabel('VIDEO DƯỢC SĨ · 720P', color: const Color(0x55FFFFFF))),
        SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const StatusBar(dark: true),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: T.pageH),
                child: Row(children: [
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      microLabel('TELEHEALTH · DFOI-29', color: T.greenMid3),
                      const SizedBox(height: 4),
                      Text('DS. Hoàng Mai', style: serif(17, weight: FontWeight.w600, color: T.ground)),
                      const SizedBox(height: 2),
                      Text('04:32 · kết nối tốt', style: serif(12, color: T.greenMid3)),
                    ]),
                  ),
                  Container(width: 96, height: 128, decoration: BoxDecoration(color: T.dark3, border: Border.all(color: const Color(0x33FFFFFF), width: 1)), child: Icon(PhosphorIconsDuotone.user, size: 30, color: const Color(0x55FFFFFF))),
                ]),
              ),
              const Spacer(),
              Container(
                margin: const EdgeInsets.symmetric(horizontal: T.pageH),
                padding: const EdgeInsets.all(12),
                decoration: const BoxDecoration(color: Color(0x22FFFFFF), border: Border(left: BorderSide(color: T.greenMid2, width: 3))),
                child: Text('Dược sĩ khuyến nghị đổi kháng sinh — đã ghi vào hồ sơ.', style: serif(12.5, color: const Color(0xDDFFFFFF), height: 1.45)),
              ),
              const SizedBox(height: 20),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: T.pageH),
                child: Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
                  _ctrl(PhosphorIconsDuotone.microphone, 52, T.red, false, () {}),
                  _ctrl(PhosphorIconsDuotone.videoCamera, 52, T.red, false, () {}),
                  _ctrl(PhosphorIconsDuotone.phoneX, 66, T.red, true, () => go(context, 's35')),
                  _ctrl(PhosphorIconsDuotone.chatCircleText, 52, T.red, false, () => go(context, 's33')),
                  _ctrl(PhosphorIconsDuotone.dotsThree, 52, T.red, false, () {}),
                ]),
              ),
              const SizedBox(height: 12),
              const GestureIndicator(light: true),
            ],
          ),
        ),
      ]),
    );
  }
}

// 35 · Kết thúc & đánh giá (Rating).
class S35 extends StatelessWidget {
  const S35({super.key});
  @override
  Widget build(BuildContext context) {
    Widget row(String k, String v, {Color color = T.ink}) => Container(
          padding: const EdgeInsets.symmetric(vertical: 12),
          decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: T.n300, width: 1))),
          child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
            Text(k, style: serif(13, color: T.n700)),
            Text(v, style: serif(14, weight: FontWeight.w600, color: color)),
          ]),
        );
    return Screen(
      masthead: const Masthead(kicker: 'RATING · DFOI-18', title: 'Kết thúc phiên tư vấn'),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          row('Dược sĩ', 'DS. Hoàng Mai'),
          row('Thời lượng', '11 phút 20 giây'),
          row('Chi phí', '50.000₫ · đã trừ từ ví', color: T.red),
          row('Ghi chú hồ sơ', 'Đã lưu', color: T.green),
          const SectionLabel('BẠN ĐÁNH GIÁ PHIÊN NÀY'),
          Row(children: [
            for (var i = 0; i < 5; i++)
              Padding(padding: const EdgeInsets.only(right: 8), child: Icon(i < 4 ? PhosphorIconsFill.star : PhosphorIconsDuotone.star, size: 33, color: i < 4 ? T.green : T.n400)),
            const SizedBox(width: 8),
            Text('4/5 · Hữu ích', style: serif(13, color: T.n700)),
          ]),
          const SectionLabel('ĐIỀU GÌ TỐT?'),
          Wrap(spacing: 10, runSpacing: 10, children: [
            Chip2('Giải thích rõ', selected: true),
            Chip2('Trả lời nhanh', selected: true),
            Chip2('Thân thiện'),
            Chip2('Đúng chuyên môn'),
          ]),
          const SizedBox(height: 16),
          Container(
            height: 66,
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(border: Border.all(color: T.n400, width: 1), borderRadius: BorderRadius.circular(2)),
            child: Text('Thêm nhận xét (không bắt buộc)…', style: serif(13.5, color: T.n500)),
          ),
          const SizedBox(height: 20),
          PrimaryButton('Gửi đánh giá', onTap: () => goRoot(context, 's14')),
          const SizedBox(height: 8),
          Center(child: GestureDetector(onTap: () => go(context, 's42'), child: Text('Có vấn đề? Gửi khiếu nại', style: serif(12.5, color: T.red, decoration: TextDecoration.underline)))),
        ],
      ),
    );
  }
}
