// Group E — Đơn thuốc & OCR (screens 18–22).
import 'package:flutter/material.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';
import '../design.dart';

// 18 · Đơn thuốc của tôi (Prescriptions). Tab: Thuốc.
class S18 extends StatelessWidget {
  const S18({super.key});

  Widget _tile(BuildContext c, dynamic icon, String label, String sub, {required bool filled, required VoidCallback onTap}) =>
      Expanded(
        child: GestureDetector(
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: filled ? T.green : null,
              border: Border.all(color: filled ? T.green : T.ink, width: 1),
              borderRadius: BorderRadius.circular(2),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(icon, size: 30, color: filled ? T.ground : T.green),
                const SizedBox(height: 30),
                Text(label, style: serif(15.5, weight: FontWeight.w600, color: filled ? T.ground : T.ink)),
                const SizedBox(height: 4),
                Text(sub, style: serif(10.5, weight: FontWeight.w600, spacing: 1, color: filled ? T.greenMid3 : T.n600)),
              ],
            ),
          ),
        ),
      );

  Widget _rx(BuildContext c, String title, String source, String drugs, int alerts, VoidCallback onTap) => GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 14),
          decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: T.n300, width: 1))),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(children: [
                Expanded(child: Text(title, style: serif(16, weight: FontWeight.w600))),
                if (alerts > 0) ...[Tag('$alerts cảnh báo', bg: T.redTint, fg: T.red), const SizedBox(width: 10)],
                GestureDetector(
                  onTap: () => go(c, 's19', 'edit'),
                  child: PhosphorIcon(PhosphorIconsDuotone.pencilSimple, size: 18, color: T.n600),
                ),
              ]),
              const SizedBox(height: 4),
              Text(source, style: serif(12, color: T.n600)),
              const SizedBox(height: 8),
              Text(drugs, style: serif(12.5, color: T.n800, height: 1.5)),
            ],
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    return Screen(
      tab: 's18',
      masthead: const Masthead(kicker: 'THUỐC · UC-32', title: 'Đơn thuốc của tôi', trailing: '2 đơn'),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _tile(context, PhosphorIconsDuotone.scan, 'Quét đơn thuốc', 'OCR · UC-37', filled: true, onTap: () => go(context, 's20')),
                const SizedBox(width: 12),
                _tile(context, PhosphorIconsDuotone.plusCircle, 'Thêm thủ công', 'NHẬP TAY', filled: false, onTap: () => go(context, 's19')),
              ],
            ),
          ),
          const SectionLabel('ĐANG DÙNG'),
          _rx(context, 'Đơn ĐTĐ + Tăng huyết áp', 'BV Chợ Rẫy · 02/08', 'Metformin · Amlodipine · Insulin Mixtard · Atorvastatin', 0, () => go(context, 's27')),
          _rx(context, 'Đơn kháng sinh', 'Phòng khám An Khang · 03/08', 'Amoxicillin 500mg · Paracetamol', 1, () => go(context, 's23')),
          const SectionLabel('CÔNG CỤ'),
          HairlineRow(leading: PhosphorIcon(PhosphorIconsDuotone.listChecks, size: 22, color: T.green), title: 'Tương tác đa thuốc', chevron: true, onTap: () => go(context, 's24')),
          HairlineRow(leading: PhosphorIcon(PhosphorIconsDuotone.clockCounterClockwise, size: 22, color: T.green), title: 'Nhật ký uống thuốc', subtitle: 'Liều đã uống / bỏ lỡ · UC-36', chevron: true, onTap: () => go(context, 's49')),
          HairlineRow(leading: PhosphorIcon(PhosphorIconsDuotone.bellRinging, size: 22, color: T.green), title: 'Nhắc mua thêm thuốc', chevron: true, onTap: () => go(context, 's26')),
          HairlineRow(leading: PhosphorIcon(PhosphorIconsDuotone.magnifyingGlass, size: 22, color: T.green), title: 'Tra cứu dược thư', chevron: true, onTap: () => go(context, 's36')),
        ],
      ),
    );
  }
}

// 19 · Thêm thuốc thủ công.
class S19 extends StatefulWidget {
  const S19({super.key});
  @override
  State<S19> createState() => _S19State();
}

class _S19State extends State<S19> {
  int doses = 2;
  @override
  Widget build(BuildContext context) {
    final edit = routeArg(context) == 'edit';
    Widget stepBtn(dynamic i, bool filled, VoidCallback onTap) => GestureDetector(
          onTap: onTap,
          child: Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: filled ? T.green : null,
              border: Border.all(color: filled ? T.green : T.ink, width: 1),
              borderRadius: BorderRadius.circular(2),
            ),
            child: Icon(i, size: 18, color: filled ? T.ground : T.ink),
          ),
        );
    return Screen(
      masthead: Masthead(
          kicker: edit ? 'SỬA LỊCH · UC-34' : 'NHẬP TAY · UC-33',
          title: edit ? 'Sửa lịch nhắc' : 'Thêm thuốc',
          back: true,
          onBack: () => go(context, 's18')),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          UnderlineField('Tên thuốc', 'Metformin 500mg',
              focused: true, suffix: PhosphorIcon(PhosphorIconsDuotone.magnifyingGlass, size: 18, color: T.n500)),
          const SizedBox(height: 20),
          Row(children: const [
            Expanded(child: UnderlineField('Dạng', 'Viên nén')),
            SizedBox(width: 16),
            Expanded(child: UnderlineField('Liều mỗi lần', '1 viên')),
          ]),
          const SectionLabel('SỐ LẦN / NGÀY'),
          Row(children: [
            stepBtn(PhosphorIconsDuotone.minus, false, () => setState(() => doses = doses > 1 ? doses - 1 : 1)),
            SizedBox(width: 56, child: Center(child: Text('$doses', style: serif(24, weight: FontWeight.w600)))),
            stepBtn(PhosphorIconsDuotone.plus, true, () => setState(() => doses++)),
          ]),
          const SectionLabel('GIỜ NHẮC'),
          Wrap(spacing: 10, runSpacing: 10, children: [
            Chip2('07:00', selected: true),
            Chip2('19:00', selected: true),
            Chip2('+ giờ', dashed: true),
          ]),
          const SizedBox(height: 20),
          Row(children: const [
            Expanded(child: UnderlineField('Số ngày', '30 ngày')),
            SizedBox(width: 16),
            Expanded(child: UnderlineField('Bữa', 'Sau ăn')),
          ]),
          const SizedBox(height: 22),
          const ToggleRow(title: 'Nhắc trước 10 phút', value: true),
          const ToggleRow(title: 'Báo thức chạy offline', rationale: 'Vẫn kêu khi không có mạng.', value: true),
          const SizedBox(height: 24),
          PrimaryButton(edit ? 'Lưu thay đổi' : 'Lưu lịch nhắc', onTap: () => go(context, 's18')),
          if (edit) ...[
            const SizedBox(height: 10),
            SecondaryButton('Xoá lịch nhắc này', border: T.red, text: T.red, onTap: () => go(context, 's18')),
            const SizedBox(height: 10),
            Text('Xoá lịch nhắc không xoá nhật ký liều đã ghi trước đó (UC-35).',
                style: serif(11.5, color: T.n600, height: 1.45)),
          ],
        ],
      ),
    );
  }
}

// 20 · Quét đơn thuốc (OCR capture) — dark screen.
class S20 extends StatelessWidget {
  const S20({super.key});
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: T.dark1,
      body: SafeArea(
        child: Column(
          children: [
            const StatusBar(dark: true),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: T.pageH, vertical: 8),
              child: Row(children: [
                GestureDetector(onTap: () => go(context, 's18'), child: PhosphorIcon(PhosphorIconsDuotone.x, size: 24, color: T.ground)),
                Expanded(child: Column(children: [
                  microLabel('QUÉT ĐƠN · UC-37', color: T.greenMid3),
                  const SizedBox(height: 4),
                  Text('Quét đơn thuốc', style: serif(16, weight: FontWeight.w600, color: T.ground)),
                ])),
                PhosphorIcon(PhosphorIconsDuotone.lightning, size: 22, color: T.ground),
              ]),
            ),
            Expanded(
              child: Container(
                margin: const EdgeInsets.all(20),
                decoration: BoxDecoration(color: T.dark2, border: Border.all(color: const Color(0x33FFFFFF), width: 1)),
                child: Stack(
                  children: [
                    // corner brackets
                    for (final a in [Alignment.topLeft, Alignment.topRight, Alignment.bottomLeft, Alignment.bottomRight])
                      Align(alignment: a, child: Container(width: 34, height: 34, margin: const EdgeInsets.all(16), decoration: BoxDecoration(border: Border(
                        top: a == Alignment.topLeft || a == Alignment.topRight ? const BorderSide(color: T.ground, width: 2) : BorderSide.none,
                        bottom: a == Alignment.bottomLeft || a == Alignment.bottomRight ? const BorderSide(color: T.ground, width: 2) : BorderSide.none,
                        left: a == Alignment.topLeft || a == Alignment.bottomLeft ? const BorderSide(color: T.ground, width: 2) : BorderSide.none,
                        right: a == Alignment.topRight || a == Alignment.bottomRight ? const BorderSide(color: T.ground, width: 2) : BorderSide.none,
                      )))),
                    Center(child: Container(height: 2, color: T.red)),
                    Positioned(bottom: 18, left: 0, right: 0, child: Center(child: Text('Căn đơn thuốc vào khung', style: serif(12.5, color: const Color(0xCCFFFFFF))))),
                  ],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: T.pageH),
              child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                Container(padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7), decoration: BoxDecoration(border: Border.all(color: T.greenMid3), borderRadius: BorderRadius.circular(2)), child: Text('Tự động cắt', style: serif(12, color: T.greenMid3))),
                const SizedBox(width: 10),
                Container(padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7), decoration: BoxDecoration(border: Border.all(color: const Color(0x33FFFFFF)), borderRadius: BorderRadius.circular(2)), child: Text('Nhiều trang', style: serif(12, color: const Color(0xCCFFFFFF)))),
              ]),
            ),
            const SizedBox(height: 20),
            Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
              Container(width: 44, height: 44, decoration: BoxDecoration(color: T.dark3, borderRadius: BorderRadius.circular(2)), child: PhosphorIcon(PhosphorIconsDuotone.images, size: 22, color: T.ground)),
              GestureDetector(
                onTap: () => go(context, 's21'),
                child: Container(width: 74, height: 74, decoration: BoxDecoration(color: T.ground, shape: BoxShape.circle, border: Border.all(color: const Color(0x55FFFFFF), width: 5)), child: PhosphorIcon(PhosphorIconsDuotone.camera, size: 30, color: T.green)),
              ),
              PhosphorIcon(PhosphorIconsDuotone.arrowsClockwise, size: 26, color: T.ground),
            ]),
            const SizedBox(height: 12),
            const GestureIndicator(light: true),
          ],
        ),
      ),
    );
  }
}

// 21 · AI đang xử lý (OCR pipeline).
class S21 extends StatelessWidget {
  const S21({super.key});
  @override
  Widget build(BuildContext context) {
    Widget step(String label, String meta, int state) {
      // 0 done, 1 running, 2 pending
      Widget icon;
      if (state == 0) icon = PhosphorIcon(PhosphorIconsDuotone.checkCircle, size: 20, color: T.green);
      else if (state == 1) icon = PhosphorIcon(PhosphorIconsDuotone.circleNotch, size: 20, color: T.green);
      else icon = PhosphorIcon(PhosphorIconsDuotone.circle, size: 20, color: T.n400);
      return Opacity(
        opacity: state == 2 ? 0.5 : 1,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 12),
          decoration: BoxDecoration(border: Border(bottom: BorderSide(color: state == 1 ? T.ink : T.n300, width: 1))),
          child: Row(children: [
            icon,
            const SizedBox(width: 12),
            Expanded(child: Text(label, style: serif(14.5, weight: state == 1 ? FontWeight.w700 : FontWeight.w400))),
            Text(meta, style: serif(12, color: T.n600)),
          ]),
        ),
      );
    }

    return Screen(
      masthead: Masthead(kicker: 'OCR · UC-37', title: 'AI đang xử lý', back: true, onBack: () => go(context, 's20')),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            height: 172,
            decoration: BoxDecoration(color: T.surface, border: Border.all(color: T.n300, width: 1)),
            child: Stack(children: [
              Center(child: Container(height: 2, color: T.green)),
              Positioned(top: 10, left: 12, child: microLabel('ẢNH ĐÃ CHỤP', color: T.n600, size: 9.5)),
            ]),
          ),
          const SizedBox(height: 16),
          Stack(children: [
            Container(height: 3, color: T.n300),
            FractionallySizedBox(widthFactor: 0.72, child: Container(height: 3, color: T.green)),
          ]),
          const SizedBox(height: 8),
          step('Nhận diện văn bản (OCR)', '1.2s', 0),
          step('Tách dòng thuốc', '0.8s', 0),
          step('Đối chiếu dược thư', 'đang chạy', 1),
          step('Kiểm tra xung đột RAG', '', 2),
          step('Tạo lịch nhắc', '', 2),
          const SizedBox(height: 12),
          Text('Ảnh gốc được giữ lại để đối chiếu khi cần.', style: serif(12, color: T.n600, height: 1.45)),
          const SizedBox(height: 24),
          PrimaryButton('Xem kết quả', onTap: () => go(context, 's22')),
        ],
      ),
    );
  }
}

// 22 · Xác nhận kết quả OCR (OCR review).
class S22 extends StatelessWidget {
  const S22({super.key});
  @override
  Widget build(BuildContext context) {
    Widget drug(String name, String schedule, String conf, {bool low = false}) {
      final row = Container(
          padding: EdgeInsets.fromLTRB(low ? T.pageH : 0, 12, low ? T.pageH : 0, 12),
          decoration: BoxDecoration(
            color: low ? T.redTint : null,
            border: Border(bottom: BorderSide(color: low ? T.red : T.n300, width: 1)),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(children: [
                      Text(name, style: serif(15.5, weight: FontWeight.w600, color: low ? T.redDeep : T.ink)),
                      if (low) ...[const SizedBox(width: 6), PhosphorIcon(PhosphorIconsDuotone.pencilSimple, size: 15, color: T.red)],
                    ]),
                    const SizedBox(height: 3),
                    Text(schedule, style: serif(12.5, color: low ? T.redDeep : T.n700)),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Tag(conf, bg: low ? T.redTint2 : (conf.contains('88') ? T.n200 : T.greenTint), fg: low ? T.redDeeper : (conf.contains('88') ? T.n700 : T.green)),
            ],
          ),
        );
      return low ? bleed(context, row) : row;
    }
    return Screen(
      masthead: Masthead(kicker: 'DUYỆT OCR · UC-37', title: 'Xác nhận kết quả', back: true, onBack: () => go(context, 's20'), trailing: '94% KHỚP'),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Panel(
            bg: T.redTint,
            border: T.red,
            child: Row(children: [
              PhosphorIcon(PhosphorIconsDuotone.warning, size: 18, color: T.red),
              const SizedBox(width: 10),
              Expanded(child: Text('2 dòng có độ tin cậy thấp — cần xác nhận.', style: serif(13, color: T.redDeep))),
            ]),
          ),
          const SizedBox(height: 12),
          drug('Metformin 500mg', '2 lần/ngày · sau ăn', '99%'),
          drug('Amlodipine 5mg', '1 lần/ngày · sáng', '98%'),
          drug('Atorvastatin 20mg', '1 lần/ngày · tối', '96%'),
          drug('Paracetamol 500mg', 'khi cần', '88%'),
          drug('Insulin Mixtard', "Liều đọc được: '10 UI' — cần xác nhận", '71%', low: true),
          const InkRule(top: 16, bottom: 10),
          Text('Nguồn: BV Chợ Rẫy · BS. Trần Quốc · 02/08/2026', style: serif(11.5, color: T.n600)),
          const SizedBox(height: 20),
          PrimaryButton('Lưu & kiểm tra an toàn', onTap: () => go(context, 's23')),
          const SizedBox(height: 6),
          Center(child: GestureDetector(onTap: () => go(context, 's19'), child: Text('Sửa thủ công từng dòng', style: serif(13, color: T.ink, decoration: TextDecoration.underline)))),
        ],
      ),
    );
  }
}
