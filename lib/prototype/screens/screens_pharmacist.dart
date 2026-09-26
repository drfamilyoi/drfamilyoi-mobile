// Group H — Tư vấn dược sĩ (screens 31–35, 55).
import 'package:flutter/material.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';
import '../design.dart';

// 31 · Gặp dược sĩ — UC-56 xem/chọn, UC-63 tư vấn ngay, lối vào UC-57 đặt lịch. Tab: Dược sĩ.
// Quyền tư vấn thuộc gói Gold Health (BR-25/66/72) — không có phí theo lượt.
class S31 extends StatefulWidget {
  const S31({super.key});
  @override
  State<S31> createState() => _S31State();
}

class _S31State extends State<S31> {
  int mode = 0; // 0 = tư vấn ngay (UC-63), 1 = đặt lịch (UC-57)
  int picked = 0;
  int method = 0; // 0 nhắn tin, 1 gọi thoại, 2 gọi video

  // (viết tắt, tên, chuyên môn, đánh giá, đang trực, đang bận)
  static const _list = [
    ('HM', 'DS. Hoàng Mai', 'Dược lâm sàng · 8 năm', '★ 4.9 · 312 ca', true, false),
    ('LT', 'DS. Lê Tuấn', 'Dược cộng đồng · 5 năm', '★ 4.8 · 210 ca', true, false),
    ('PV', 'DS. Phạm Vy', 'Dược lâm sàng · 6 năm', '★ 4.9 · 188 ca', true, true),
    ('NQ', 'DS. Ngô Quân', 'Dược bệnh viện · 11 năm', '★ 4.7 · 402 ca', false, false),
  ];

  @override
  Widget build(BuildContext context) {
    final instant = mode == 0;
    final sel = _list[picked];
    final name = sel.$2;
    final onDuty = sel.$5;
    final busy = sel.$6;
    return Screen(
      masthead: const Masthead(kicker: 'DƯỢC SĨ · UC-56', title: 'Gặp dược sĩ'),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          GestureDetector(
            onTap: () => go(context, 's39'),
            child: Panel(
              bg: T.greenTint,
              border: T.green,
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                microLabel('GÓI GOLD HEALTH · CÒN 18 NGÀY', color: T.green, size: 9.5),
                const SizedBox(height: 6),
                Text(
                    'Tư vấn nhắn tin, thoại và video không giới hạn cho bạn và thành viên các nhóm bạn làm chủ. '
                    'Không tính phí theo lượt.',
                    style: serif(12.5, color: T.n800, height: 1.45)),
              ]),
            ),
          ),
          const SizedBox(height: 16),
          Segmented(const ['Tư vấn ngay', 'Đặt lịch'], selected: mode, onTap: (i) => setState(() => mode = i)),
          const SectionLabel('CHỦ ĐỀ'),
          Wrap(spacing: 10, runSpacing: 10, children: [
            Chip2('Xung đột dị ứng', selected: true),
            Chip2('Giải thích đơn'),
            Chip2('Liều dùng'),
            Chip2('Khác'),
          ]),
          SectionLabel(instant ? '3 DƯỢC SĨ ĐANG TRỰC' : 'CHỌN DƯỢC SĨ', color: T.green),
          const InkRule(bottom: 4),
          for (var i = 0; i < _list.length; i++) _row(i, instant),
          const SizedBox(height: 18),
          if (instant) ...[
            const SectionLabel('HÌNH THỨC'),
            Row(children: [
              Expanded(child: Chip2('Nhắn tin', selected: method == 0, onTap: () => setState(() => method = 0))),
              const SizedBox(width: 10),
              Expanded(child: Chip2('Gọi thoại', selected: method == 1, onTap: () => setState(() => method = 1))),
              const SizedBox(width: 10),
              Expanded(child: Chip2('Gọi video', selected: method == 2, onTap: () => setState(() => method = 2))),
            ]),
            const SizedBox(height: 10),
            Text(
              method == 0
                  ? 'Tin nhắn không xếp hàng đợi — dược sĩ trả lời khi rảnh.'
                  : (busy
                      ? 'Dược sĩ đang trong cuộc gọi khác. Bạn sẽ vào hàng đợi (UC-65).'
                      : 'Cuộc gọi kết nối ngay khi dược sĩ chấp nhận.'),
              style: serif(11.5, color: T.n600, height: 1.45),
            ),
            const SizedBox(height: 14),
            // Ngoài ca thì không nhận tư vấn ngay (BR-63); vẫn đặt lịch được (BR-64).
            if (onDuty)
              PrimaryButton('Tư vấn ngay với $name', onTap: () {
                if (method == 0) return go(context, 's33');
                go(context, busy ? 's32' : 's34');
              })
            else
              SecondaryButton('$name đang ngoài ca — chuyển sang đặt lịch',
                  border: T.n400, text: T.n500, onTap: () => setState(() => mode = 1)),
          ] else ...[
            Text('Khung giờ đặt lịch lấy từ lịch trực dược sĩ đã cấu hình, không phụ thuộc trạng thái hiện tại.',
                style: serif(11.5, color: T.n600, height: 1.45)),
            const SizedBox(height: 14),
            PrimaryButton('Chọn khung giờ với $name', onTap: () => go(context, 's55')),
          ],
          const SizedBox(height: 10),
          GhostButton('Lịch hẹn & lịch sử tư vấn', onTap: () => go(context, 's51')),
        ],
      ),
    );
  }

  Widget _row(int i, bool instant) {
    final (initials, name, spec, rating, onDuty, busy) = _list[i];
    return GestureDetector(
      onTap: () => setState(() => picked = i),
      behavior: HitTestBehavior.opaque,
      child: Opacity(
        // Ngoài ca hiển thị xám mờ trên màn hình khách hàng (BR-59).
        opacity: (!onDuty && instant) ? 0.45 : 1,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 12),
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: i == picked ? T.ink : T.n300, width: 1)),
          ),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Stack(children: [
              Avatar(initials, size: 44),
              Positioned(
                right: 0,
                bottom: 0,
                child: Container(
                  width: 11,
                  height: 11,
                  decoration: BoxDecoration(
                    color: onDuty ? T.green : T.n500,
                    shape: BoxShape.circle,
                    border: Border.all(color: T.ground, width: 1.5),
                  ),
                ),
              ),
            ]),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(name, style: serif(15.5, weight: FontWeight.w600)),
                const SizedBox(height: 2),
                Text(spec, style: serif(12, color: T.n700)),
                const SizedBox(height: 4),
                Text(rating, style: serif(12, color: T.green)),
              ]),
            ),
            const SizedBox(width: 8),
            Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
              Tag(onDuty ? (busy ? 'Đang bận' : 'Đang trực') : 'Ngoài ca',
                  bg: onDuty ? (busy ? T.redTint : T.greenTint) : T.n200,
                  fg: onDuty ? (busy ? T.red : T.green) : T.n700),
              const SizedBox(height: 6),
              if (busy)
                Text('2 người chờ', style: serif(11, color: T.n600))
              else if (i == picked)
                PhosphorIcon(PhosphorIconsDuotone.checkCircle, size: 17, color: T.green),
            ]),
          ]),
        ),
      ),
    );
  }
}

// 32 · Hàng đợi cuộc gọi (UC-65 vào & xem vị trí, UC-67 rời hàng đợi).
// Chỉ thoại/video mới xếp hàng — nhắn tin thì không (BR-68).
class S32 extends StatelessWidget {
  const S32({super.key});
  @override
  Widget build(BuildContext context) {
    Widget ring(double size, Color color) => Container(
          width: size,
          height: size,
          decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: color, width: 1)),
        );
    Widget check(dynamic icon, String text, {bool spin = false}) => Container(
          padding: const EdgeInsets.symmetric(vertical: 12),
          decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: T.n300, width: 1))),
          child: Row(children: [
            Icon(icon, size: 20, color: spin ? T.n500 : T.green),
            const SizedBox(width: 12),
            Expanded(child: Text(text, style: serif(14, height: 1.4))),
          ]),
        );
    return Screen(
      masthead: Masthead(
          kicker: 'HÀNG ĐỢI · UC-65', title: 'Đang chờ đến lượt', back: true, onBack: () => go(context, 's31')),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SizedBox(height: 16),
          Center(
            child: SizedBox(
              width: 180,
              height: 180,
              child: Stack(alignment: Alignment.center, children: [
                ring(180, T.greenMid3),
                ring(130, T.greenMid2),
                ring(90, T.greenMid),
                Container(
                  width: 72,
                  height: 72,
                  alignment: Alignment.center,
                  decoration: const BoxDecoration(color: T.green, shape: BoxShape.circle),
                  child: Text('2', style: serif(34, weight: FontWeight.w700, color: T.ground)),
                ),
              ]),
            ),
          ),
          const SizedBox(height: 24),
          Center(child: microLabel('GỌI VIDEO · DS. PHẠM VY', color: T.green)),
          const SizedBox(height: 10),
          Center(child: Text('Bạn ở vị trí thứ 2', style: serif(22, weight: FontWeight.w600))),
          const SizedBox(height: 8),
          Center(child: Text('Ước tính còn ~8 phút · đã chờ 00:12', style: serif(14, color: T.n600))),
          const SizedBox(height: 22),
          check(PhosphorIconsDuotone.checkCircle, 'Thuộc gói Gold Health — không tính phí theo lượt'),
          check(PhosphorIconsDuotone.checkCircle, 'Đã đính kèm đơn thuốc + hồ sơ dị ứng'),
          check(PhosphorIconsDuotone.circleNotch, 'Dược sĩ đang trong cuộc gọi khác…', spin: true),
          const SizedBox(height: 18),
          Panel(
            bg: T.greenTint,
            border: T.green,
            child: Text('Không muốn chờ? Nhắn tin không phải xếp hàng — dược sĩ trả lời khi xong cuộc gọi.',
                style: serif(12.5, color: T.n800, height: 1.45)),
          ),
          const SizedBox(height: 14),
          PrimaryButton('Nhắn tin thay vì chờ', onTap: () => go(context, 's33')),
          const SizedBox(height: 10),
          SecondaryButton('Rời hàng đợi', border: T.red, text: T.red, onTap: () => go(context, 's31')),
        ],
      ),
    );
  }
}

// 33 · Chat tư vấn real-time (UC-68 nhắn tin, UC-69 gửi tệp/ảnh, UC-73 kết thúc phiên) — custom masthead.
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
                GestureDetector(onTap: () => go(context, 's31'), child: PhosphorIcon(PhosphorIconsDuotone.arrowLeft, size: 22)),
                const SizedBox(width: 12),
                Stack(children: [
                  const Avatar('HM', size: 34),
                  Positioned(right: 0, bottom: 0, child: Container(width: 9, height: 9, decoration: BoxDecoration(color: T.green, shape: BoxShape.circle, border: Border.all(color: T.ground, width: 1.5)))),
                ]),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('DS. Hoàng Mai', style: serif(15.5, weight: FontWeight.w600)),
                    Text('Đang trực · phiên Gold Health', style: serif(11.5, color: T.green)),
                  ]),
                ),
                GestureDetector(
                  onTap: () => go(context, 's34'),
                  child: Container(width: 34, height: 34, decoration: const BoxDecoration(color: T.green, shape: BoxShape.circle), child: PhosphorIcon(PhosphorIconsDuotone.videoCamera, size: 18, color: T.ground)),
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
                    PhosphorIcon(PhosphorIconsDuotone.fileText, size: 18, color: T.green),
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
                  PhosphorIcon(PhosphorIconsDuotone.paperclip, size: 22, color: T.n600),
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

// 34 · Gọi thoại/video (UC-70; UC-73 kết thúc phiên) — dark full-bleed.
class S34 extends StatelessWidget {
  const S34({super.key});
  Widget _ctrl(dynamic icon, double size, Color color, bool filled, VoidCallback onTap) => GestureDetector(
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
                      microLabel('TELEHEALTH · UC-70', color: T.greenMid3),
                      const SizedBox(height: 4),
                      Text('DS. Hoàng Mai', style: serif(17, weight: FontWeight.w600, color: T.ground)),
                      const SizedBox(height: 2),
                      Text('04:32 · kết nối tốt', style: serif(12, color: T.greenMid3)),
                    ]),
                  ),
                  Container(width: 96, height: 128, decoration: BoxDecoration(color: T.dark3, border: Border.all(color: const Color(0x33FFFFFF), width: 1)), child: PhosphorIcon(PhosphorIconsDuotone.user, size: 30, color: const Color(0x55FFFFFF))),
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

// 35 · Kết thúc & đánh giá (UC-73 kết thúc, UC-75 đánh giá).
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
      masthead: const Masthead(kicker: 'KẾT THÚC · UC-73/75', title: 'Kết thúc phiên tư vấn'),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          row('Dược sĩ', 'DS. Hoàng Mai'),
          row('Thời lượng', '11 phút 20 giây'),
          row('Chi phí', 'Thuộc gói Gold Health', color: T.green),
          row('Ghi chú hồ sơ', 'Đã lưu', color: T.green),
          const SectionLabel('BẠN ĐÁNH GIÁ PHIÊN NÀY'),
          Row(children: [
            for (var i = 0; i < 5; i++)
              Padding(padding: const EdgeInsets.only(right: 8), child: PhosphorIcon(i < 4 ? PhosphorIconsFill.star : PhosphorIconsDuotone.star, size: 33, color: i < 4 ? T.green : T.n400)),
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

// 55 · Đặt lịch tư vấn (UC-57 đặt, UC-61 đổi lịch khi arg == 'reschedule').
// Khung giờ đến từ lịch trực dược sĩ đã cấu hình (BR-58/64).
class S55 extends StatefulWidget {
  const S55({super.key});
  @override
  State<S55> createState() => _S55State();
}

class _S55State extends State<S55> {
  int day = 1;
  int slot = 2;

  static const _days = [
    ('T4', '03/09', true),
    ('T5', '04/09', true),
    ('T6', '05/09', true),
    ('T7', '06/09', false),
    ('CN', '07/09', false),
    ('T2', '08/09', true),
    ('T9', '09/09', true),
  ];
  // (giờ, còn trống)
  static const _slots = [
    ('08:00', true),
    ('08:30', false),
    ('09:00', true),
    ('09:30', true),
    ('14:00', false),
    ('14:30', true),
    ('15:00', true),
    ('15:30', true),
  ];

  @override
  Widget build(BuildContext context) {
    final again = routeArg(context) == 'reschedule';
    return Screen(
      masthead: Masthead(
          kicker: again ? 'ĐỔI LỊCH · UC-61' : 'ĐẶT LỊCH · UC-57',
          title: again ? 'Đổi lịch hẹn' : 'Đặt lịch tư vấn',
          back: true,
          onBack: () => go(context, again ? 's51' : 's31')),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            const Avatar('HM', size: 46),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('DS. Hoàng Mai', style: serif(17, weight: FontWeight.w600)),
                const SizedBox(height: 3),
                Text('Dược lâm sàng · ★ 4.9 · 312 ca', style: serif(12.5, color: T.n700)),
              ]),
            ),
            const Tag('Gold'),
          ]),
          if (again) ...[
            const SizedBox(height: 16),
            Panel(
              bg: T.greenTint,
              border: T.green,
              child: Text('Lịch hiện tại: 05/09/2026 · 09:00. Chọn khung giờ mới rồi gửi yêu cầu — '
                  'khung giờ cũ được trả lại ngay khi dược sĩ xác nhận.',
                  style: serif(12.5, color: T.n800, height: 1.45)),
            ),
          ],
          const SectionLabel('NGÀY'),
          SizedBox(
            height: 68,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: _days.length,
              separatorBuilder: (_, __) => const SizedBox(width: 10),
              itemBuilder: (_, i) {
                final (dow, date, open) = _days[i];
                final on = i == day;
                return GestureDetector(
                  onTap: open ? () => setState(() => day = i) : null,
                  child: Opacity(
                    opacity: open ? 1 : 0.4,
                    child: Container(
                      width: 60,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: on ? T.green : Colors.transparent,
                        border: Border.all(color: on ? T.green : T.n400, width: 1),
                        borderRadius: BorderRadius.circular(2),
                      ),
                      child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                        Text(dow,
                            style: serif(11.5, weight: FontWeight.w600, color: on ? T.greenTint2 : T.n600)),
                        const SizedBox(height: 4),
                        Text(date,
                            style: serif(14, weight: FontWeight.w600, color: on ? T.ground : T.ink)),
                      ]),
                    ),
                  ),
                );
              },
            ),
          ),
          const SectionLabel('KHUNG GIỜ TRỐNG'),
          const InkRule(bottom: 12),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              for (var i = 0; i < _slots.length; i++)
                Opacity(
                  opacity: _slots[i].$2 ? 1 : 0.35,
                  child: SizedBox(
                    width: 78,
                    child: Chip2(_slots[i].$1,
                        selected: i == slot,
                        onTap: _slots[i].$2 ? () => setState(() => slot = i) : null),
                  ),
                ),
            ],
          ),
          const SectionLabel('CHỦ ĐỀ'),
          const UnderlineField('Bạn muốn hỏi gì?', 'Xung đột dị ứng Amoxicillin', focused: true),
          const SizedBox(height: 20),
          Panel(
            bg: T.redTint,
            border: T.red,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              microLabel('GÓI GOLD HẾT HẠN 22/09/2026', color: T.red, size: 9.5),
              const SizedBox(height: 6),
              Text('Nếu gói hết hạn trước giờ hẹn, lịch này sẽ bị tự động huỷ, khung giờ được trả lại và '
                  'cả hai bên nhận thông báo. Mua lại Gold không khôi phục lịch đã huỷ.',
                  style: serif(12.5, color: T.redDeep, height: 1.45)),
            ]),
          ),
          const SizedBox(height: 16),
          PrimaryButton(again ? 'Gửi yêu cầu đổi lịch' : 'Gửi yêu cầu đặt lịch',
              onTap: () => go(context, 's51')),
          const SizedBox(height: 10),
          Text('Dược sĩ có thể chấp nhận hoặc từ chối yêu cầu. Bạn sẽ nhận thông báo khi có phản hồi.',
              style: serif(11.5, color: T.n600, height: 1.45)),
        ],
      ),
    );
  }
}
