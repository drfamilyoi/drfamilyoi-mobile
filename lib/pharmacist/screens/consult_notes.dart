// Group F — Notes & advice (UC-PHAR-08 · UC 59, 50).
import 'package:flutter/material.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';
import '../design.dart';

/// 24 · Ghi chú SOAP — the legal record. Signing is gated on the checkbox.
class P24SoapNote extends StatefulWidget {
  const P24SoapNote({super.key});
  @override
  State<P24SoapNote> createState() => _P24SoapNoteState();
}

class _P24SoapNoteState extends State<P24SoapNote> {
  bool _signed = false;

  Widget _soap(String letter, String caption, String text, {bool emphasis = false}) =>
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Text(letter,
                  style: serif(19, weight: FontWeight.w600, color: T.primary)),
              const SizedBox(width: 8),
              microLabel(caption, size: 9.5, track: 0.16),
            ],
          ),
          Container(
            padding: const EdgeInsets.fromLTRB(0, 7, 0, 9),
            decoration: BoxDecoration(
              border: Border(
                bottom: BorderSide(
                    color: emphasis ? T.ink : T.n400, width: emphasis ? 1.5 : 1),
              ),
            ),
            child: Text(text, style: serif(14, height: 1.5)),
          ),
        ],
      );

  @override
  Widget build(BuildContext context) => PScreen(
        top: PharmTopBar(
          kicker: 'Consultation note · UC-PHAR-08',
          title: 'Ghi chú ca #2846',
          back: true,
          onBack: () => back(context),
          trailing: 'Nháp',
        ),
        body: gap(15, [
          const Panel(
            'AI đã soạn nháp từ nội dung chat. Bạn phải đọc lại và ký tên — ghi chú là hồ sơ pháp lý của ca tư vấn.',
            icon: PhosphorIconsDuotone.sparkle,
            iconColor: T.primary,
          ),
          _soap('S', 'Subjective · bệnh nhân kể',
              'BN nữ 68t, ĐTĐ2 + THA, được BS kê thêm Amlodipin 5mg, lo ngại tương tác với Metformin và Aspirin đang dùng.'),
          _soap('O', 'Objective · dữ liệu',
              'HA 148/92 (3 ngày trước), HbA1c 7.4%, eGFR 62. Đang dùng 4 thuốc. Dị ứng: Penicillin (cao), Aspirin (TB), tôm cua.'),
          _soap('A', 'Assessment · nhận định',
              'Không có tương tác chống chỉ định. Cặp Amlodipin × Metformin cần theo dõi hạ HA thế đứng do tuổi. Cần xác minh lại mức dị ứng Aspirin đã ghi trong hồ sơ.',
              emphasis: true),
          _soap('P', 'Plan · kế hoạch',
              'Uống Amlodipin buổi sáng sau ăn. Tự đo HA 3 ngày liên tiếp, ghi vào app. Đứng lên chậm. Tái khám BS nếu HA < 100/60 hoặc phù mắt cá.'),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              microLabel('Gắn nhãn ca', size: 9.5, track: 0.16),
              const SizedBox(height: 8),
              chips(const [
                Chip2('Tương tác thuốc', selected: true, size: 12),
                Chip2('Người cao tuổi', selected: true, size: 12),
                Chip2('+ Nhãn', dashed: true, size: 12),
              ]),
            ],
          ),
          GestureDetector(
            onTap: () => setState(() => _signed = !_signed),
            behavior: HitTestBehavior.opaque,
            child: Container(
              padding: const EdgeInsets.symmetric(vertical: 11),
              decoration: const BoxDecoration(
                  border: Border(top: BorderSide(color: T.n300))),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  PhosphorIcon(
                      _signed
                          ? PhosphorIconsDuotone.checkSquare
                          : PhosphorIconsDuotone.square,
                      size: 18,
                      color: _signed ? T.primary : T.n500),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Text(
                        'Tôi xác nhận nội dung ghi chú và ký với CCHN 04-1198/HCM',
                        style: serif(13, height: 1.45, color: T.n800)),
                  ),
                ],
              ),
            ),
          ),
        ]),
        // ponytail: signing gate is the whole point of the screen — keep it real.
        footer: Row(
          children: [
            Expanded(
              child: Btn('Ký & gửi lời khuyên',
                  pad: 14,
                  size: 13.5,
                  bg: _signed ? T.primary : T.n400,
                  onTap: _signed ? () => go(context, 'p25') : null),
            ),
            const SizedBox(width: 9),
            GestureDetector(
              onTap: () => back(context),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 14),
                decoration: BoxDecoration(
                    border: Border.all(color: T.ink),
                    borderRadius: BorderRadius.circular(2)),
                child: Text('Lưu nháp', style: serif(13)),
              ),
            ),
          ],
        ),
      );
}

/// 25 · Lời khuyên gửi bệnh nhân — the patient-facing advice document.
class P25PatientAdvice extends StatelessWidget {
  const P25PatientAdvice({super.key});

  Widget _item(String num, List<InlineSpan> spans,
          {bool escalation = false, bool last = false}) =>
      Container(
        padding: const EdgeInsets.symmetric(vertical: 8),
        decoration: BoxDecoration(
          border: Border(
              bottom: last ? BorderSide.none : const BorderSide(color: T.n300)),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 18,
              child: Text(num,
                  style: serif(15,
                      weight: FontWeight.w600,
                      color: escalation ? T.red : T.primary)),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: RichText(
                text: TextSpan(
                  style: serif(13.5,
                      height: 1.5, color: escalation ? T.redDeepest : T.ink),
                  children: spans,
                ),
              ),
            ),
          ],
        ),
      );

  static TextSpan _b(String t, {bool esc = false}) => TextSpan(
      text: t,
      style: serif(13.5,
          weight: FontWeight.w600, height: 1.5, color: esc ? T.redDeepest : T.ink));

  @override
  Widget build(BuildContext context) => PScreen(
        top: PharmTopBar(
          kicker: 'Written advice · UC-PHAR-08',
          title: 'Lời khuyên gửi bệnh nhân',
          back: true,
          onBack: () => back(context),
        ),
        body: gap(14, [
          Text(
              'Bản này bệnh nhân giữ lại trong app, đọc được cả khi offline, và có thể xuất PDF cho bác sĩ. Viết bằng lời thường, tránh thuật ngữ.',
              style: serif(13, color: T.n700, height: 1.5)),
          Container(
            padding: const EdgeInsets.fromLTRB(15, 15, 15, 17),
            decoration: BoxDecoration(border: Border.all(color: T.ink)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(
                  padding: const EdgeInsets.only(bottom: 9),
                  decoration: const BoxDecoration(
                      border: Border(bottom: BorderSide(color: T.n300))),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Expanded(
                          child: microLabel('Lời khuyên dược sĩ',
                              color: T.primary, size: 10, track: 0.16)),
                      Text('04.08.2026', style: serif(10.5, color: T.n700)),
                    ],
                  ),
                ),
                const SizedBox(height: 11),
                Text(
                    'Ba thuốc của cô uống chung được, chỉ cần theo dõi huyết áp mấy ngày đầu.',
                    style: serif(16, weight: FontWeight.w600, height: 1.25)),
                const SizedBox(height: 12),
                _item('1', [
                  const TextSpan(text: 'Amlodipin uống '),
                  _b('buổi sáng sau ăn'),
                  const TextSpan(text: ', cùng lúc với Metformin sáng.'),
                ]),
                _item('2', [
                  const TextSpan(text: 'Ba ngày đầu, '),
                  _b('đo huyết áp mỗi tối'),
                  const TextSpan(text: ' và ghi vào app để tôi xem lại.'),
                ]),
                _item('3', [
                  const TextSpan(text: 'Khi đứng lên từ giường hoặc ghế, '),
                  _b('đứng chậm'),
                  const TextSpan(text: ' — thuốc mới có thể gây choáng nhẹ.'),
                ]),
                _item('!', [
                  const TextSpan(text: 'Gọi lại ngay nếu '),
                  _b('phù mắt cá chân', esc: true),
                  const TextSpan(text: ', choáng nhiều, hoặc huyết áp dưới 100/60.'),
                ], escalation: true, last: true),
                const SizedBox(height: 13),
                Container(
                  padding: const EdgeInsets.only(top: 11),
                  decoration: const BoxDecoration(
                      border: Border(top: BorderSide(color: T.ink))),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('DS. Trần Minh Khoa',
                                style: serif(13.5, weight: FontWeight.w600)),
                            const SizedBox(height: 2),
                            microLabel('CCHN 04-1198/HCM', size: 10.5, track: 0.09),
                          ],
                        ),
                      ),
                      Container(
                        width: 44,
                        height: 44,
                        color: T.n200,
                        alignment: Alignment.center,
                        child: Text('QR xác\nthực',
                            textAlign: TextAlign.center,
                            style: serif(8,
                                height: 1.3, spacing: 0.48, color: T.n700)),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const ToggleRow('Tạo nhắc đo huyết áp cho bệnh nhân',
              rationale: '3 ngày · 20:00 · cần bệnh nhân đồng ý',
              value: true,
              topRule: true),
        ]),
        footer: Row(
          children: [
            Expanded(
              child: Btn('Gửi cho bệnh nhân',
                  pad: 14, size: 13.5, onTap: () => go(context, 'p26')),
            ),
            const SizedBox(width: 9),
            GestureDetector(
              onTap: () => back(context),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 14),
                decoration: BoxDecoration(
                    border: Border.all(color: T.ink),
                    borderRadius: BorderRadius.circular(2)),
                child: Text('Sửa', style: serif(13)),
              ),
            ),
          ],
        ),
      );
}

/// 26 · Kết thúc phiên — session Completed (UC 73) and the payable-minute
/// record it produces (BR-76, BR-81).
class P26SessionEnd extends StatelessWidget {
  const P26SessionEnd({super.key});
  @override
  Widget build(BuildContext context) => PScreen(
        top: const PharmTopBar(
            kicker: 'Session completed · UC 73', title: 'Kết thúc phiên #2846'),
        padding: const EdgeInsets.fromLTRB(T.pageH, 18, T.pageH, 16),
        body: gap(16, [
          Container(
            padding: const EdgeInsets.only(bottom: 15),
            decoration:
                const BoxDecoration(border: Border(bottom: BorderSide(color: T.ink))),
            child: Row(
              children: [
                Container(
                  width: 46,
                  height: 46,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: T.tint,
                    shape: BoxShape.circle,
                    border: Border.all(color: T.primary),
                  ),
                  child: const PhosphorIcon(PhosphorIconsDuotone.checkCircle,
                      size: 20, color: T.primary),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Đã gửi lời khuyên',
                          style: serif(19, weight: FontWeight.w600, height: 1.15)),
                      const SizedBox(height: 2),
                      Text('Ghi chú đã ký · bệnh nhân nhận được lúc 09:52',
                          style: serif(12, color: T.n700)),
                    ],
                  ),
                ),
              ],
            ),
          ),
          cellGrid(cols: 2, [
            statCell('Thời gian kết nối', '31:25',
                valueSize: 24,
                pad: const EdgeInsets.symmetric(horizontal: 13, vertical: 12)),
            statCell('Hình thức', 'Video',
                valueSize: 24,
                pad: const EdgeInsets.symmetric(horizontal: 13, vertical: 12)),
          ]),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SectionHead('Tính tiền phiên này'),
              KV('Thời gian kết nối đo được', money('31 phút 25 giây')),
              KV('Điều kiện', money('Cuộc gọi từ 1 phút')),
              KV('Đơn giá', money('30.000 đ / phiên')),
              KV.total('Cộng vào kỳ tháng 08',
                  money('30.000 đ', color: T.primary, size: 16, w: FontWeight.w600)),
              const SizedBox(height: 7),
              Text(
                  'Phiên có cuộc gọi kết nối từ 1 phút được tính một lần, dù gọi lại nhiều lần. Tin nhắn trong phiên không tính tiền. Kỳ tháng 08 được Admin chuyển khoản trước 05.09.',
                  style: serif(11.5, color: T.n700, height: 1.45)),
            ],
          ),
          Container(
            padding: const EdgeInsets.all(13),
            decoration: BoxDecoration(border: Border.all(color: T.n300)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                microLabel('Theo dõi sau ca', size: 10, track: 0.16),
                const SizedBox(height: 9),
                Row(
                  children: [
                    Expanded(
                        child: Text('Nhắc tôi xem lại huyết áp cô Lan',
                            style: serif(13.5))),
                    Text('Sau 3 ngày', style: serif(12, color: T.primary)),
                  ],
                ),
              ],
            ),
          ),
        ]),
        footer: Column(
          children: [
            Btn('Về ca trực · nhận phiên tiếp',
                size: 14, onTap: () => goRoot(context, 'p11')),
            const SizedBox(height: 9),
            Btn('Xem thu nhập & thanh toán',
                bg: Colors.transparent,
                fg: T.ink,
                border: T.ink,
                pad: 12,
                size: 13.5,
                onTap: () => goRoot(context, 'p29')),
          ],
        ),
      );
}
