// Group E — Consultation room (UC-PHAR-06/07 · UC 54, 55, 56, 58, 67).
import 'package:flutter/material.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';
import '../design.dart';

/// 19 · Phòng tư vấn · chat — text consultation and file sharing
/// (UC 68, 69). BR-68: text generates no payout and never enters the call queue.
class P19Chat extends StatelessWidget {
  const P19Chat({super.key});

  Widget _tab(BuildContext context, String label, String to, {bool sides = false}) =>
      Expanded(
        child: GestureDetector(
          onTap: () => go(context, to),
          behavior: HitTestBehavior.opaque,
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 9),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              border: sides
                  ? const Border(
                      left: BorderSide(color: T.onInk22),
                      right: BorderSide(color: T.onInk22))
                  : null,
            ),
            child: microLabel(label, color: T.accent, size: 10.5, track: 0.11),
          ),
        ),
      );

  Widget _bubble(String text, String time,
          {bool outbound = false, Widget? attachment}) =>
      Align(
        alignment: outbound ? Alignment.centerRight : Alignment.centerLeft,
        child: FractionallySizedBox(
          alignment: outbound ? Alignment.centerRight : Alignment.centerLeft,
          widthFactor: outbound ? 0.82 : 0.80,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 11),
            decoration: BoxDecoration(
              color: outbound ? T.primary : T.n200,
              borderRadius: BorderRadius.circular(2),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ?attachment,
                if (text.isNotEmpty)
                  Text(text,
                      style: serif(14,
                          height: 1.5, color: outbound ? T.ground : T.ink)),
                const SizedBox(height: 5),
                Text(time,
                    style: serif(10, color: outbound ? T.onInk70 : T.n600)),
              ],
            ),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) => PScreen(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
        top: Container(
          color: T.ink,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const StatusBar(time: '9:44'),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 11),
                child: Row(
                  children: [
                    GestureDetector(
                      onTap: () => goRoot(context, 'p17'),
                      child: Container(
                        width: 26,
                        height: 26,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          border: Border.all(color: T.onInk45),
                          borderRadius: BorderRadius.circular(2),
                        ),
                        child: const PhosphorIcon(PhosphorIconsDuotone.arrowLeft,
                            size: 14, color: T.onInk),
                      ),
                    ),
                    const SizedBox(width: 11),
                    const Avatar('NL',
                        size: 34, fill: T.primary, border: T.accent, text: T.onInk),
                    const SizedBox(width: 11),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Nguyễn Thị Lan · 68',
                              style: serif(15,
                                  weight: FontWeight.w600,
                                  height: 1.1,
                                  color: T.onInk)),
                          const SizedBox(height: 2),
                          microLabel('Ca #2846 · 04:12 · đang tính giờ',
                              color: T.accent, size: 10.5, track: 0.1),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    GestureDetector(
                      onTap: () => go(context, 'p22'),
                      child: Container(
                        width: 34,
                        height: 34,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                            color: T.primary, borderRadius: BorderRadius.circular(2)),
                        child: const PhosphorIcon(PhosphorIconsDuotone.videoCamera,
                            size: 16, color: T.ground),
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                decoration: const BoxDecoration(
                    border: Border(top: BorderSide(color: T.onInk22))),
                child: Row(
                  children: [
                    _tab(context, 'EMR', 'p20'),
                    _tab(context, 'Thuốc đang dùng', 'p21', sides: true),
                    _tab(context, 'Ghi chú', 'p24'),
                  ],
                ),
              ),
              Container(height: 3, color: T.primary),
            ],
          ),
        ),
        body: gap(11, [
          Container(
            padding: const EdgeInsets.fromLTRB(12, 11, 12, 11),
            decoration: const BoxDecoration(
              color: T.redTint,
              border: Border(left: BorderSide(color: T.red, width: 3)),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const PhosphorIcon(PhosphorIconsDuotone.warning, size: 17, color: T.red),
                const SizedBox(width: 9),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('AI gắn cờ: Amlodipin × Metformin',
                          style: serif(12,
                              weight: FontWeight.w600, color: T.redDeepest)),
                      const SizedBox(height: 2),
                      Text(
                          'Không chống chỉ định, nhưng cần theo dõi hạ huyết áp thế đứng ở người cao tuổi.',
                          style: serif(11.5, height: 1.45, color: T.redDeepest)),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Center(child: microLabel('Hôm nay · 09:41', color: T.n600, size: 10, track: 0.16)),
          _bubble(
              'Chào dược sĩ. Bác sĩ mới kê thêm Amlodipin 5mg cho tôi. Tôi đang uống Metformin và Aspirin, uống chung có sao không ạ?',
              '09:41'),
          Align(
            alignment: Alignment.centerLeft,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 11),
              decoration: BoxDecoration(
                  color: T.n200, borderRadius: BorderRadius.circular(2)),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const PhosphorIcon(PhosphorIconsDuotone.paperclip,
                          size: 13, color: T.n700),
                      const SizedBox(width: 7),
                      Text('don-thuoc-0308.jpg', style: serif(11, color: T.n700)),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Container(
                    width: 150,
                    height: 96,
                    color: T.n300,
                    alignment: Alignment.center,
                    child: microLabel('Ảnh đơn thuốc',
                        color: T.n700, size: 10.5, track: 0.1),
                  ),
                ],
              ),
            ),
          ),
          _bubble(
              'Chào cô Lan. Ba thuốc này dùng chung được, không có tương tác chống chỉ định. Cô uống Amlodipin buổi sáng sau ăn, và nên đo huyết áp sau 3 ngày đầu.',
              '09:43 · Đã xem',
              outbound: true),
          Align(
            alignment: Alignment.centerLeft,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 9),
              decoration: BoxDecoration(
                  color: T.n200, borderRadius: BorderRadius.circular(2)),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: const [
                  _Dot(T.n600),
                  SizedBox(width: 5),
                  _Dot(T.n500),
                  SizedBox(width: 5),
                  _Dot(T.n400),
                ],
              ),
            ),
          ),
        ]),
        footer: Padding(
          padding: const EdgeInsets.only(top: 12),
          child: Wrap(
            spacing: 7,
            runSpacing: 7,
            children: [
              GestureDetector(
                onTap: () => go(context, 'p25'),
                child: const Chip2('+ Gửi lời khuyên', selected: true, size: 11.5),
              ),
              GestureDetector(
                onTap: () => go(context, 'p23'),
                child: const Chip2('Tra dược thư', size: 11.5),
              ),
              GestureDetector(
                onTap: () => go(context, 'p26'),
                child: const Chip2('Kết thúc ca', size: 11.5),
              ),
            ],
          ),
        ),
        bottom: Container(
          padding: const EdgeInsets.fromLTRB(16, 11, 16, 11),
          decoration: const BoxDecoration(
              color: T.ground, border: Border(top: BorderSide(color: T.ink))),
          child: SafeArea(
            top: false,
            child: Row(
              children: [
                const PhosphorIcon(PhosphorIconsDuotone.paperclip, size: 19, color: T.n700),
                const SizedBox(width: 10),
                Expanded(
                  child: Container(
                    padding: const EdgeInsets.only(bottom: 6),
                    decoration: const BoxDecoration(
                        border: Border(bottom: BorderSide(color: T.n400))),
                    child: Text('Nhập câu trả lời…', style: serif(14, color: T.n600)),
                  ),
                ),
                const SizedBox(width: 10),
                Container(
                  width: 38,
                  height: 38,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                      color: T.primary, borderRadius: BorderRadius.circular(2)),
                  child: const PhosphorIcon(PhosphorIconsDuotone.paperPlaneRight,
                      size: 17, color: T.ground),
                ),
              ],
            ),
          ),
        ),
      );
}

class _Dot extends StatelessWidget {
  final Color color;
  const _Dot(this.color);
  @override
  Widget build(BuildContext context) => Container(
      width: 6,
      height: 6,
      decoration: BoxDecoration(color: color, shape: BoxShape.circle));
}

/// 20 · EMR · hồ sơ bệnh nhân — read-only, scoped to the active session only
/// (UC 71, BR-34: access is revoked when the session ends).
class P20PatientRecord extends StatelessWidget {
  const P20PatientRecord({super.key});
  @override
  Widget build(BuildContext context) => PScreen(
        top: PharmTopBar(
          kicker: 'EMR · UC-PHAR-06',
          title: 'Hồ sơ bệnh nhân',
          back: true,
          onBack: () => back(context),
          trailing: 'Chỉ đọc',
        ),
        body: gap(15, [
          Container(
            padding: const EdgeInsets.only(bottom: 14),
            decoration:
                const BoxDecoration(border: Border(bottom: BorderSide(color: T.ink))),
            child: Row(
              children: [
                const Avatar('NL', size: 52, border: null),
                const SizedBox(width: 13),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Nguyễn Thị Lan',
                          style: serif(18, weight: FontWeight.w600)),
                      const SizedBox(height: 3),
                      microLabel('Nữ · 68 tuổi · O+ · #AD-10482',
                          size: 11.5, track: 0.09),
                    ],
                  ),
                ),
              ],
            ),
          ),
          cellGrid([
            statCell('Huyết áp', '148/92',
                sub: '3 ngày trước', subColor: T.redDeep, valueSize: 19),
            statCell('HbA1c', '7.4', unit: '%', sub: 'Tháng 6', valueSize: 19),
            statCell('eGFR', '62', sub: 'Giảm nhẹ', valueSize: 19),
          ]),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              microLabel('Dị ứng · phải kiểm tra trước khi khuyên', color: T.red),
              const SizedBox(height: 8),
              chips(const [
                Chip2('Penicillin · Cao', bg: T.redTint, fg: T.redDeepest),
                Chip2('Aspirin · Trung bình', bg: T.redTint, fg: T.redDeep),
                Chip2('Tôm cua · Cao', bg: T.redTint, fg: T.redDeepest),
              ]),
            ],
          ),
          Column(
            children: [
              const SectionHead('Bệnh lý nền'),
              KV('Đái tháo đường type 2', Text('Từ 2016', style: serif(14, color: T.n700)),
                  kColor: T.ink),
              KV('Tăng huyết áp độ 1', Text('Từ 2021', style: serif(14, color: T.n700)),
                  kColor: T.ink),
              KV('Suy thận mạn giai đoạn 2',
                  Text('Từ 2024', style: serif(14, color: T.n700)),
                  kColor: T.ink),
            ],
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SectionHead('Tuân thủ 30 ngày'),
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 11),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    RichText(
                      text: TextSpan(
                        text: '86',
                        style: serif(32,
                            weight: FontWeight.w600, height: 1, color: T.primary),
                        children: [
                          TextSpan(
                              text: '%',
                              style: serif(14,
                                  weight: FontWeight.w600, color: T.primary)),
                        ],
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text('Bỏ 12 liều, hầu hết là liều tối của Metformin.',
                          style: serif(12.5, height: 1.45, color: T.n700)),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ]),
        footer: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Btn('Xem 4 thuốc đang dùng',
                      pad: 13, size: 13, onTap: () => go(context, 'p21')),
                ),
                const SizedBox(width: 9),
                GestureDetector(
                  onTap: () => back(context),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 13),
                    decoration: BoxDecoration(
                        border: Border.all(color: T.ink),
                        borderRadius: BorderRadius.circular(2)),
                    child: Text('Về chat', style: serif(13)),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Text(
                'Bạn chỉ xem được EMR trong thời gian ca mở và 24 giờ sau khi kết thúc. Mọi lần mở đều được ghi nhật ký.',
                style: serif(11, height: 1.5, color: T.n700)),
          ],
        ),
      );
}

/// 21 · Thuốc đang dùng — current meds + interaction summary.
class P21CurrentMeds extends StatelessWidget {
  const P21CurrentMeds({super.key});

  Widget _med(String name, Widget badge, String regimen,
          {String? note, Color noteColor = T.n700, bool isNew = false, bool first = false}) =>
      Container(
        padding: const EdgeInsets.symmetric(vertical: 13),
        decoration: BoxDecoration(
          border: Border(
            top: first ? const BorderSide(color: T.ink) : BorderSide.none,
            bottom: const BorderSide(color: T.n300),
          ),
        ),
        child: IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(width: 4, color: isNew ? T.red : T.primary),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                            child: Text(name,
                                style: serif(15.5, weight: FontWeight.w600))),
                        const SizedBox(width: 8),
                        badge,
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(regimen, style: serif(12.5, color: T.n700)),
                    if (note != null) ...[
                      const SizedBox(height: 4),
                      Text(note, style: serif(12, color: noteColor, height: 1.4)),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      );

  @override
  Widget build(BuildContext context) => PScreen(
        top: PharmTopBar(
          kicker: 'Current meds · UC-PHAR-06',
          title: 'Thuốc đang dùng',
          back: true,
          onBack: () => back(context),
          trailing: '4 thuốc',
        ),
        body: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _med('Amlodipin 5 mg', const Pill.alert('Mới thêm'),
                '1 viên · sáng sau ăn · từ 03.08',
                note: 'Theo dõi hạ huyết áp thế đứng — bệnh nhân 68 tuổi.',
                noteColor: T.redDeepest,
                isNew: true,
                first: true),
            _med('Metformin 850 mg',
                Text('Tuân thủ 74%', style: serif(11, color: T.n700)),
                '2 viên · sáng & tối sau ăn · từ 2016',
                note: 'eGFR 62 — vẫn dùng được, không cần giảm liều.'),
            _med('Aspirin 81 mg',
                Text('Tuân thủ 95%', style: serif(11, color: T.n700)),
                '1 viên · sáng sau ăn · từ 2021',
                note:
                    'Hồ sơ ghi dị ứng Aspirin mức trung bình — cần xác nhận lại với bệnh nhân.',
                noteColor: T.redDeepest),
            _med('Atorvastatin 20 mg',
                Text('Tuân thủ 88%', style: serif(11, color: T.n700)),
                '1 viên · tối · từ 2022'),
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(13),
              decoration:
                  BoxDecoration(color: T.tint, border: Border.all(color: T.primary)),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  microLabel('Kiểm tra tương tác · 6 cặp',
                      color: T.deep, size: 10, track: 0.16),
                  const SizedBox(height: 9),
                  _pair('Amlodipin × Metformin', 'Cần theo dõi', bold: true),
                  const SizedBox(height: 6),
                  _pair('Aspirin × Atorvastatin', 'Không đáng kể'),
                  const SizedBox(height: 6),
                  _pair('4 cặp còn lại', 'Không đáng kể'),
                ],
              ),
            ),
          ],
        ),
        footer: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Btn('Viết lời khuyên',
                      pad: 13, size: 13, onTap: () => go(context, 'p25')),
                ),
                const SizedBox(width: 9),
                GestureDetector(
                  onTap: () => go(context, 'p23'),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 13),
                    decoration: BoxDecoration(
                        border: Border.all(color: T.ink),
                        borderRadius: BorderRadius.circular(2)),
                    child: Text('Tra dược thư', style: serif(13)),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 9),
            Text(
                'Danh sách do bệnh nhân và OCR đơn thuốc tạo ra — không phải hồ sơ kê đơn chính thức của bệnh viện.',
                style: serif(11, height: 1.5, color: T.n700)),
          ],
        ),
      );

  static Widget _pair(String k, String v, {bool bold = false}) => Row(
        children: [
          Expanded(child: Text(k, style: serif(13, color: T.deep))),
          Text(v,
              style: serif(13,
                  weight: bold ? FontWeight.w600 : FontWeight.w400, color: T.deep)),
        ],
      );
}

/// 22 · Gọi video — voice/video consultation (UC 70). The connected duration
/// shown here is what BR-76 turns into payable whole minutes.
class P22VideoCall extends StatelessWidget {
  const P22VideoCall({super.key});

  Widget _ctl(dynamic icon, {VoidCallback? onTap, bool end = false}) =>
      GestureDetector(
        onTap: onTap,
        child: Container(
          width: 52,
          height: 52,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: end ? T.red : const Color(0x29F3F2F2),
            shape: BoxShape.circle,
            border: end ? null : Border.all(color: T.onInk30),
          ),
          child: PhosphorIcon(icon, size: end ? 22 : 20, color: T.onInk),
        ),
      );

  Widget _overlay(Widget child, {EdgeInsets? pad}) => Container(
        color: const Color(0xA8141312),
        padding: pad ?? const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        child: child,
      );

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: T.videoInk,
        body: Stack(
          children: [
            Positioned.fill(
              child: Container(
                color: T.n800,
                alignment: Alignment.center,
                child: microLabel('Video bệnh nhân',
                    color: const Color(0x80F3F2F2), size: 11, track: 0.18),
              ),
            ),
            SafeArea(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const StatusBar(time: '9:47'),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(18, 8, 18, 0),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            _overlay(Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Container(
                                    width: 7,
                                    height: 7,
                                    decoration: const BoxDecoration(
                                        color: T.red, shape: BoxShape.circle)),
                                const SizedBox(width: 6),
                                microLabel('Đang ghi hình',
                                    color: T.onInk, size: 11, track: 0.1),
                              ],
                            )),
                            const SizedBox(width: 9),
                            _overlay(Text('06:24',
                                style: serif(11,
                                    weight: FontWeight.w600,
                                    spacing: 1.1,
                                    color: T.onInk,
                                    tabular: true))),
                          ],
                        ),
                        const SizedBox(height: 7),
                        // BR-76: only whole connected minutes are payable.
                        Align(
                          alignment: Alignment.centerLeft,
                          child: _overlay(Text('6 phút trọn vẹn · 3.000 đ',
                              style: serif(11,
                                  weight: FontWeight.w600,
                                  color: T.accent,
                                  tabular: true))),
                        ),
                        const SizedBox(height: 10),
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 250),
                          child: _overlay(
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                microLabel('Phiên #2846 · UC 70',
                                    color: T.accent, size: 10, track: 0.14),
                                const SizedBox(height: 3),
                                Text('Nguyễn Thị Lan · 68',
                                    style: serif(15,
                                        weight: FontWeight.w600, color: T.onInk)),
                                const SizedBox(height: 2),
                                Text('Dị ứng: Penicillin, Aspirin, tôm cua',
                                    style: serif(11.5, color: const Color(0xBFF3F2F2))),
                              ],
                            ),
                            pad: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
                          ),
                        ),
                        const SizedBox(height: 6),
                        Align(
                          alignment: Alignment.centerRight,
                          child: Container(
                            width: 104,
                            height: 150,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: T.deep,
                              border: Border.all(color: const Color(0x59F3F2F2)),
                            ),
                            child: Text('Camera\ncủa bạn',
                                textAlign: TextAlign.center,
                                style: serif(10,
                                    height: 1.4,
                                    spacing: 1.4,
                                    color: T.onInk60)),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const Spacer(),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(18, 0, 18, 16),
                    child: Column(
                      children: [
                        _overlay(
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const PhosphorIcon(PhosphorIconsDuotone.warning,
                                  size: 17, color: T.reminder),
                              const SizedBox(width: 9),
                              Expanded(
                                child: Text(
                                    'Nhắc: xác nhận lại mức dị ứng Aspirin trước khi kết luận về thuốc chống kết tập tiểu cầu.',
                                    style: serif(12,
                                        height: 1.45,
                                        color: const Color(0xE6F3F2F2))),
                              ),
                            ],
                          ),
                          pad: const EdgeInsets.symmetric(horizontal: 13, vertical: 11),
                        ),
                        const SizedBox(height: 16),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            _ctl(PhosphorIconsDuotone.microphone),
                            _ctl(PhosphorIconsDuotone.videoCamera),
                            _ctl(PhosphorIconsDuotone.notePencil,
                                onTap: () => go(context, 'p24')),
                            _ctl(PhosphorIconsDuotone.firstAidKit,
                                onTap: () => go(context, 'p20')),
                            _ctl(PhosphorIconsDuotone.phoneX,
                                end: true, onTap: () => go(context, 'p26')),
                          ],
                        ),
                        const HomePill(light: true, top: 14, bottom: 0),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
}

/// 23 · Tra dược thư trong ca — in-call monograph lookup (UC 47).
class P23InCallDrugLookup extends StatelessWidget {
  const P23InCallDrugLookup({super.key});
  @override
  Widget build(BuildContext context) => PScreen(
        top: PharmTopBar(
          kicker: 'Quick lookup · UC-PHAR-06',
          title: 'Tra dược thư trong ca',
          back: true,
          onBack: () => back(context),
        ),
        body: gap(14, [
          Container(
            padding: const EdgeInsets.only(bottom: 8),
            decoration: const BoxDecoration(
                border: Border(bottom: BorderSide(color: T.ink, width: 1.5))),
            child: Row(
              children: [
                const PhosphorIcon(PhosphorIconsDuotone.magnifyingGlass,
                    size: 18, color: T.primary),
                const SizedBox(width: 9),
                Expanded(child: Text('amlodipin', style: serif(16.5))),
                Text('12 kết quả', style: serif(11, color: T.n700)),
              ],
            ),
          ),
          Column(
            children: [
              const SectionHead('Chuyên luận'),
              Container(
                padding: const EdgeInsets.symmetric(vertical: 12),
                decoration: const BoxDecoration(
                    border: Border(bottom: BorderSide(color: T.n300))),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                            child: Text('Amlodipin besilat',
                                style: serif(17, weight: FontWeight.w600))),
                        const SizedBox(width: 8),
                        const Pill('Chẹn kênh Ca²⁺', size: 11),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text('Viên nén 5 mg, 10 mg · uống 1 lần/ngày',
                        style: serif(12.5, color: T.n700)),
                  ],
                ),
              ),
              KV(
                  'Liều người cao tuổi',
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 200),
                    child: Text('Bắt đầu 2.5 mg/ngày',
                        textAlign: TextAlign.right, style: serif(14)),
                  )),
              KV(
                  'Suy thận',
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 200),
                    child: Text('Không cần điều chỉnh',
                        textAlign: TextAlign.right, style: serif(14)),
                  )),
              KV(
                  'Thời điểm uống',
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 200),
                    child: Text('Sáng, không phụ thuộc bữa ăn',
                        textAlign: TextAlign.right, style: serif(14)),
                  )),
            ],
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              microLabel('Tác dụng phụ thường gặp', color: T.red),
              const SizedBox(height: 8),
              chips(const [
                Chip2('Phù mắt cá (10%)', bg: T.n200, fg: T.ink),
                Chip2('Đau đầu', bg: T.n200, fg: T.ink),
                Chip2('Đỏ mặt', bg: T.n200, fg: T.ink),
                Chip2('Hạ HA thế đứng', bg: T.redTint, fg: T.redDeep),
              ]),
            ],
          ),
          Container(
            padding: const EdgeInsets.all(13),
            decoration: BoxDecoration(border: Border.all(color: T.n300)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                microLabel('Đối chiếu với hồ sơ cô Lan', size: 10, track: 0.16),
                const SizedBox(height: 7),
                Text(
                    'Không trùng dị ứng đã ghi. Có 1 cặp cần theo dõi (Metformin). eGFR 62 không phải chống chỉ định.',
                    style: serif(13, height: 1.5)),
              ],
            ),
          ),
        ]),
        footer: Row(
          children: [
            Expanded(
              child: Btn('Chèn vào câu trả lời',
                  pad: 13, size: 13, onTap: () => back(context)),
            ),
            const SizedBox(width: 9),
            GestureDetector(
              onTap: () => back(context),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 13),
                decoration: BoxDecoration(
                    border: Border.all(color: T.ink),
                    borderRadius: BorderRadius.circular(2)),
                child: Text('Đóng', style: serif(13)),
              ),
            ),
          ],
        ),
      );
}
