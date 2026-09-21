// Groups I–L — Dược thư, Ví, Báo cáo, Hỗ trợ & Cài đặt (36–39, 41–44).
// Screen 40 (Chỉ số theo dõi / Vitals) removed per requirement.
import 'package:flutter/material.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';
import '../design.dart';
import '../../features/auth/auth_service.dart' show signOut, supabaseReady;

// 36 · Tra cứu dược thư (Dictionary).
class S36 extends StatelessWidget {
  const S36({super.key});
  @override
  Widget build(BuildContext context) {
    Widget cls(String name, String examples, VoidCallback onTap) => GestureDetector(
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 12),
            decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: T.n300, width: 1))),
            child: Row(children: [
              Container(width: 34, height: 34, color: T.greenTint, child: PhosphorIcon(PhosphorIconsDuotone.pill, size: 18, color: T.green)),
              const SizedBox(width: 12),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(name, style: serif(15.5, weight: FontWeight.w600)),
                const SizedBox(height: 2),
                Text(examples, style: serif(12, color: T.n700)),
              ])),
              PhosphorIcon(PhosphorIconsDuotone.arrowRight, size: 16, color: T.green),
            ]),
          ),
        );
    return Screen(
      masthead: Masthead(kicker: 'DƯỢC THƯ · UC-47', title: 'Tra cứu dược thư', back: true, onBack: () => go(context, 's18')),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.all(11),
            decoration: BoxDecoration(border: Border.all(color: T.ink, width: 1), borderRadius: BorderRadius.circular(2)),
            child: Row(children: [
              PhosphorIcon(PhosphorIconsDuotone.magnifyingGlass, size: 20, color: T.green),
              const SizedBox(width: 10),
              Text('Tìm thuốc, hoạt chất…', style: serif(14, color: T.n500)),
            ]),
          ),
          const SectionLabel('TÌM GẦN ĐÂY'),
          Wrap(spacing: 8, runSpacing: 8, children: const [
            Tag('Amoxicillin', bg: T.surface, fg: T.n800),
            Tag('Metformin', bg: T.surface, fg: T.n800),
            Tag('Insulin', bg: T.surface, fg: T.n800),
          ]),
          const SectionLabel('NHÓM THUỐC PHỔ BIẾN'),
          const InkRule(bottom: 4),
          cls('Kháng sinh beta-lactam', 'Amoxicillin, Cephalexin · 42 chuyên luận', () => go(context, 's37')),
          cls('Hạ đường huyết', 'Metformin, Insulin · 28 chuyên luận', () => go(context, 's37')),
          cls('Hạ huyết áp', 'Amlodipine, Losartan · 35 chuyên luận', () => go(context, 's37')),
          cls('Hạ mỡ máu (statin)', 'Atorvastatin, Rosuvastatin · 12 chuyên luận', () => go(context, 's37')),
          const SizedBox(height: 16),
          Text('Nội dung trích từ Dược thư Quốc gia (PDF admin tải lên, UC-91) và lập chỉ mục vector cho tìm kiếm & RAG.', style: serif(11.5, color: T.n600, height: 1.45)),
        ],
      ),
    );
  }
}

// 37 · Chi tiết thuốc (Drug detail).
class S37 extends StatelessWidget {
  const S37({super.key});
  @override
  Widget build(BuildContext context) {
    Widget section(String label, String body, {Color color = T.n700}) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SectionLabel(label, color: color),
            const InkRule(bottom: 8),
            Text(body, style: serif(14, color: T.n900, height: 1.6)),
          ],
        );
    return Screen(
      masthead: Masthead(kicker: 'CHUYÊN LUẬN · UC-47', title: 'Amoxicillin', back: true, onBack: () => go(context, 's36'), trailing: '500MG'),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(spacing: 8, runSpacing: 8, children: const [
            Tag('Kháng sinh'),
            Tag('Beta-lactam'),
            Tag('Bạn dị ứng nhóm này', bg: T.redTint, fg: T.red),
          ]),
          const SizedBox(height: 12),
          Text('Amoxicillinum', style: serif(15, italic: true, color: T.n700)),
          const SizedBox(height: 12),
          section('CHỈ ĐỊNH', 'Nhiễm khuẩn đường hô hấp, tiết niệu, tai mũi họng do vi khuẩn nhạy cảm.'),
          section('LIỀU DÙNG NGƯỜI LỚN', '500mg mỗi 8 giờ, hoặc theo chỉ định của bác sĩ. Uống trước hoặc sau ăn.'),
          const SizedBox(height: 12),
          Panel(
            bg: T.redTint,
            border: T.red,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              microLabel('CHỐNG CHỈ ĐỊNH', color: T.red, size: 10),
              const SizedBox(height: 6),
              Text('Hồ sơ của bạn ghi nhận dị ứng Penicillin (Cao). Không dùng Amoxicillin.', style: serif(13.5, color: T.redDeep, height: 1.5)),
            ]),
          ),
          section('TƯƠNG TÁC ĐÁNG CHÚ Ý', ''),
          _inter('Với Allopurinol', 'Tăng nguy cơ phát ban.', T.redDeep),
          _inter('Với thức ăn', 'Không ảnh hưởng đáng kể hấp thu.', T.n700),
          const SizedBox(height: 20),
          Row(children: [
            Expanded(child: PrimaryButton('Hỏi dược sĩ', onTap: () => go(context, 's31'))),
            const SizedBox(width: 12),
            Expanded(child: SecondaryButton('Thêm vào lịch', onTap: () => go(context, 's19'))),
          ]),
          const SizedBox(height: 16),
          Center(child: Text('Dược thư Quốc gia · Cập nhật 06/2025', style: serif(11, color: T.n600))),
        ],
      ),
    );
  }

  Widget _inter(String k, String v, Color color) => Container(
        padding: const EdgeInsets.symmetric(vertical: 11),
        decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: T.n300, width: 1))),
        child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          Text(k, style: serif(13.5, weight: FontWeight.w600)),
          Flexible(child: Text(v, textAlign: TextAlign.right, style: serif(12.5, color: color))),
        ]),
      );
}

// 38 · Mua / gia hạn gói (UC-52). Thủ công, một tháng, không tự gia hạn (BR-26).
class S38 extends StatefulWidget {
  const S38({super.key});
  @override
  State<S38> createState() => _S38State();
}

class _S38State extends State<S38> {
  int plan = 1; // 0 = Family, 1 = Gold Health
  int method = 0;

  static const _plans = [
    ('Gói Gia đình', '199.999₫', 'Nhóm không giới hạn · 7 người mỗi nhóm'),
    ('Gói Gold Health', '399.999₫', 'Toàn bộ quyền lợi Gia đình + tư vấn dược sĩ không giới hạn'),
  ];

  @override
  Widget build(BuildContext context) {
    Widget radio(int i, String title, String sub, {String? price, required bool on, required VoidCallback tap}) =>
        GestureDetector(
          onTap: tap,
          behavior: HitTestBehavior.opaque,
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 13),
            decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: T.n300, width: 1))),
            child: Row(children: [
              PhosphorIcon(on ? PhosphorIconsDuotone.radioButton : PhosphorIconsDuotone.circle,
                  size: 20, color: on ? T.green : T.n400),
              const SizedBox(width: 12),
              Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, style: serif(15, weight: FontWeight.w600)),
                Text(sub, style: serif(12, color: T.n600, height: 1.4)),
              ])),
              if (price != null) ...[
                const SizedBox(width: 8),
                Text(price, style: serif(15, weight: FontWeight.w600)),
              ],
            ]),
          ),
        );

    final (name, price, _) = _plans[plan];
    return Screen(
      masthead: Masthead(
          kicker: 'THANH TOÁN · UC-52', title: 'Mua gói dịch vụ', back: true, onBack: () => go(context, 's39')),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SectionLabel('CHỌN GÓI'),
          const InkRule(bottom: 4),
          for (var i = 0; i < _plans.length; i++)
            radio(i, _plans[i].$1, _plans[i].$3,
                price: _plans[i].$2, on: plan == i, tap: () => setState(() => plan = i)),
          const SectionLabel('THỜI HẠN'),
          const InkRule(bottom: 12),
          Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
            Text('1 tháng · 22/09/2026 → 22/10/2026', style: serif(14.5, weight: FontWeight.w600)),
            const Tag('Không tự gia hạn', bg: T.n200, fg: T.n700),
          ]),
          const SizedBox(height: 8),
          Text('Gói không tự động gia hạn. Khi hết hạn bạn cần mua lại thủ công.',
              style: serif(11.5, color: T.n600, height: 1.45)),
          const SectionLabel('PHƯƠNG THỨC'),
          const InkRule(bottom: 4),
          radio(0, 'MoMo', '**** 4821', on: method == 0, tap: () => setState(() => method = 0)),
          radio(1, 'VNPay QR', 'Quét mã để thanh toán', on: method == 1, tap: () => setState(() => method = 1)),
          radio(2, 'Thẻ ngân hàng', 'Visa / Mastercard', on: method == 2, tap: () => setState(() => method = 2)),
          const SizedBox(height: 18),
          Container(
            padding: const EdgeInsets.all(12),
            color: T.surface,
            child: Column(children: [
              _sum(name, price),
              _sum('Thời hạn', '1 tháng'),
              const InkRule(top: 8, bottom: 8, color: T.n300),
              _sum('Tổng thanh toán', price, bold: true),
            ]),
          ),
          const SizedBox(height: 16),
          Panel(
            bg: T.greenTint,
            border: T.green,
            child: Text('Gia hạn thành công sẽ mở lại các nhóm đang đóng băng và bỏ khoá các thành viên vượt '
                'hạn mức, tối đa 7 người mỗi nhóm.',
                style: serif(12.5, color: T.n800, height: 1.45)),
          ),
          const SizedBox(height: 16),
          PrimaryButton('Thanh toán $price', onTap: () => go(context, 's39')),
          const SizedBox(height: 12),
          Text('Mỗi giao dịch thành công sinh một biên nhận có mã tham chiếu riêng, xem trong Lịch sử thanh toán.',
              style: serif(11.5, color: T.n600, height: 1.45)),
        ],
      ),
    );
  }

  Widget _sum(String k, String v, {bool bold = false}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          Text(k, style: serif(13, color: bold ? T.ink : T.n700, weight: bold ? FontWeight.w600 : FontWeight.w400)),
          Text(v, style: serif(14, weight: bold ? FontWeight.w700 : FontWeight.w600)),
        ]),
      );
}

// 39 · Gói dịch vụ (UC-51 so sánh gói, UC-53 trạng thái & lịch sử thanh toán).
class S39 extends StatelessWidget {
  const S39({super.key});

  Widget _plan(String name, String price, String cap, String consult, {bool current = false}) => Container(
        width: double.infinity,
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
        decoration: BoxDecoration(
          color: current ? T.greenTint : null,
          border: Border.all(color: current ? T.green : T.n300, width: current ? 1.5 : 1),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(child: Text(name, style: serif(16.5, weight: FontWeight.w600))),
            Text(price, style: serif(15.5, weight: FontWeight.w700, color: current ? T.green : T.ink)),
          ]),
          const SizedBox(height: 8),
          Text('· $cap', style: serif(12.5, color: T.n700, height: 1.5)),
          Text('· $consult', style: serif(12.5, color: T.n700, height: 1.5)),
          if (current) ...[
            const SizedBox(height: 8),
            const Tag('Đang dùng'),
          ],
        ]),
      );

  @override
  Widget build(BuildContext context) {
    Widget tx(String desc, String meta, String amount) => Container(
          padding: const EdgeInsets.symmetric(vertical: 12),
          decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: T.n300, width: 1))),
          child: Row(children: [
            Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(desc, style: serif(14.5, weight: FontWeight.w600)),
              const SizedBox(height: 2),
              Text(meta, style: serif(11.5, color: T.n600)),
            ])),
            Text(amount, style: serif(14.5, weight: FontWeight.w700)),
          ]),
        );
    return Screen(
      masthead: Masthead(
          kicker: 'GÓI DỊCH VỤ · UC-51/53', title: 'Gói dịch vụ', back: true, onBack: () => go(context, 's07')),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.only(bottom: 12),
            decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: T.ink, width: 1))),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              microLabel('GÓI ĐANG HOẠT ĐỘNG', color: T.green),
              const SizedBox(height: 8),
              Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                Expanded(child: Text('Gold Health', style: serif(30, weight: FontWeight.w600, height: 1.05))),
                Text('còn 18 ngày', style: serif(13, color: T.n700)),
              ]),
              const SizedBox(height: 6),
              Text('Kích hoạt 22/08/2026 · hết hạn 22/09/2026 · không tự động gia hạn',
                  style: serif(12.5, color: T.n700, height: 1.45)),
            ]),
          ),
          const SectionLabel('QUYỀN LỢI HIỆN CÓ'),
          const InkRule(bottom: 4),
          HairlineRow(
              leading: PhosphorIcon(PhosphorIconsDuotone.usersThree, size: 22, color: T.green),
              title: 'Nhóm gia đình không giới hạn',
              subtitle: 'Tối đa 7 người mỗi nhóm, kể cả chủ nhóm'),
          HairlineRow(
              leading: PhosphorIcon(PhosphorIconsDuotone.firstAidKit, size: 22, color: T.green),
              title: 'Tư vấn dược sĩ không giới hạn',
              subtitle: 'Đặt lịch và tư vấn ngay, thoại/video/nhắn tin — cho bạn và thành viên nhóm bạn làm chủ'),
          const SizedBox(height: 16),
          PrimaryButton('Gia hạn Gold Health · 399.999₫', onTap: () => go(context, 's38')),
          const SectionLabel('SO SÁNH GÓI'),
          const InkRule(bottom: 12),
          _plan('Miễn phí', '0₫', '1 nhóm đầu tiên, tối đa 5 người', 'Không có tư vấn dược sĩ'),
          _plan('Gói Gia đình', '199.999₫/tháng', 'Nhóm không giới hạn, 7 người mỗi nhóm',
              'Không có tư vấn dược sĩ'),
          _plan('Gói Gold Health', '399.999₫/tháng', 'Nhóm không giới hạn, 7 người mỗi nhóm',
              'Tư vấn không giới hạn cho chủ nhóm và thành viên', current: true),
          const SectionLabel('KHI GÓI HẾT HẠN'),
          const InkRule(bottom: 12),
          Panel(
            bg: T.redTint,
            border: T.red,
            child: Text('Nhóm tạo đầu tiên tiếp tục chạy theo hạn mức Miễn phí (5 người); các nhóm tạo sau bị '
                'đóng băng nhưng vẫn giữ nguyên dữ liệu. Thành viên vượt hạn mức bị khoá theo thứ tự tham gia '
                'ngược, và vẫn có thể rời nhóm.',
                style: serif(12.5, color: T.redDeep, height: 1.45)),
          ),
          const SectionLabel('LỊCH HẸN BỊ HUỶ DO HẾT GÓI'),
          const InkRule(bottom: 4),
          HairlineRow(
              title: 'DS. Lê Tuấn · 14/07 09:30',
              subtitle: 'Tự động huỷ khi Gold hết hạn 12/07 · khung giờ đã được trả lại',
              trailing: const Tag('Đã huỷ', bg: T.redTint, fg: T.red)),
          const SizedBox(height: 8),
          Text('Mua lại Gold không khôi phục lịch đã huỷ — bạn cần đặt lại.',
              style: serif(11.5, color: T.n600, height: 1.45)),
          const SectionLabel('LỊCH SỬ THANH TOÁN'),
          const InkRule(bottom: 4),
          tx('Gold Health · 1 tháng', '22/08/2026 · MoMo · #DFOI-PMT-10482', '399.999₫'),
          tx('Gói Gia đình · 1 tháng', '12/06/2026 · VNPay · #DFOI-PMT-09117', '199.999₫'),
          tx('Gold Health · 1 tháng', '12/05/2026 · MoMo · #DFOI-PMT-08640', '399.999₫'),
          const SizedBox(height: 16),
          Text('Thanh toán gói của người dùng và tiền chi trả cho dược sĩ là hai luồng tài chính tách biệt.',
              style: serif(11, color: T.n600, height: 1.45)),
        ],
      ),
    );
  }
}

// 41 · Xuất báo cáo PDF (Report export).
class S41 extends StatelessWidget {
  const S41({super.key});
  @override
  Widget build(BuildContext context) {
    Widget check(String label, bool on) => Container(
          padding: const EdgeInsets.symmetric(vertical: 12),
          decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: T.n300, width: 1))),
          child: Row(children: [
            PhosphorIcon(on ? PhosphorIconsDuotone.checkSquare : PhosphorIconsDuotone.square, size: 20, color: on ? T.green : T.n400),
            const SizedBox(width: 12),
            Text(label, style: serif(14.5)),
          ]),
        );
    return Screen(
      masthead: Masthead(kicker: 'BÁO CÁO · UC-48', title: 'Xuất báo cáo PDF', back: true, onBack: () => back(context)),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Expanded(child: Chip2('7 ngày')),
            const SizedBox(width: 10),
            Expanded(child: Chip2('30 ngày', selected: true)),
            const SizedBox(width: 10),
            Expanded(child: Chip2('90 ngày')),
          ]),
          const SectionLabel('NỘI DUNG ĐƯA VÀO BÁO CÁO'),
          check('Lịch sử tuân thủ thuốc', true),
          check('Danh sách đơn thuốc', true),
          check('Tiền sử dị ứng & bệnh mãn tính', true),
          check('Ghi chú của dược sĩ', true),
          check('Nhật ký khiếu nại', false),
          const InkRule(top: 20, bottom: 16),
          Row(children: [
            Container(width: 88, height: 88, padding: const EdgeInsets.all(8), decoration: BoxDecoration(color: Colors.white, border: Border.all(color: T.ink, width: 1)), child: PhosphorIcon(PhosphorIconsDuotone.qrCode, size: 60, color: T.ink)),
            const SizedBox(width: 14),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Kèm mã QR xác thực', style: serif(14.5, weight: FontWeight.w600)),
              const SizedBox(height: 4),
              Text('Bác sĩ quét để mở bản online gốc — chống giả mạo.', style: serif(12, color: T.n700, height: 1.45)),
            ])),
          ]),
          const SizedBox(height: 20),
          PrimaryButton('Tạo PDF (4 trang)'),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(border: Border.all(color: T.n400, width: 1), borderRadius: BorderRadius.circular(2)),
            child: Row(children: [
              PhosphorIcon(PhosphorIconsDuotone.filePdf, size: 24, color: T.red),
              const SizedBox(width: 12),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('bao-cao-an-duoc-30ngay.pdf', style: serif(13.5, weight: FontWeight.w600)),
                Text('312 KB · 04/08 12:40', style: serif(11.5, color: T.n600)),
              ])),
              PhosphorIcon(PhosphorIconsDuotone.shareNetwork, size: 22, color: T.green),
            ]),
          ),
        ],
      ),
    );
  }
}

// 42 · Gửi khiếu nại (Report issue).
class S42 extends StatelessWidget {
  const S42({super.key});
  @override
  Widget build(BuildContext context) {
    return Screen(
      masthead: Masthead(kicker: 'KHIẾU NẠI · UC-50', title: 'Gửi khiếu nại', back: true, onBack: () => go(context, 's44')),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          microLabel('LOẠI', color: T.n600, size: 10),
          const SizedBox(height: 10),
          Wrap(spacing: 10, runSpacing: 10, children: [
            Chip2('Chất lượng tư vấn', selected: true),
            Chip2('Thanh toán'),
            Chip2('Kỹ thuật'),
            Chip2('Khác'),
          ]),
          const SizedBox(height: 20),
          Container(
            padding: const EdgeInsets.only(bottom: 8),
            decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: T.ink, width: 1))),
            child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
              Text('Liên quan tới · Phiên DS. Hoàng Mai', style: serif(14)),
              PhosphorIcon(PhosphorIconsDuotone.caretDown, size: 18, color: T.n500),
            ]),
          ),
          const SizedBox(height: 20),
          Container(
            height: 118,
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(border: Border.all(color: T.n400, width: 1), borderRadius: BorderRadius.circular(2)),
            child: Text('Mô tả vấn đề (tối thiểu 20 ký tự)…', style: serif(13.5, color: T.n500)),
          ),
          const SizedBox(height: 12),
          Row(children: [
            Container(width: 64, height: 64, decoration: BoxDecoration(border: Border.all(color: T.n400, width: 1, style: BorderStyle.solid)), child: PhosphorIcon(PhosphorIconsDuotone.plus, size: 22, color: T.n500)),
            const SizedBox(width: 12),
            Container(width: 64, height: 64, color: T.surface, child: PhosphorIcon(PhosphorIconsDuotone.images, size: 22, color: T.n400)),
          ]),
          const SectionLabel('KHIẾU NẠI TRƯỚC ĐÓ'),
          const InkRule(bottom: 4),
          HairlineRow(title: 'Lỗi thanh toán trùng', subtitle: '28/07 · Đã giải quyết', trailing: const Tag('Đã xong')),
          const SizedBox(height: 20),
          PrimaryButton('Gửi khiếu nại', onTap: () => go(context, 's44')),
          const SizedBox(height: 12),
          Text('Chúng tôi phản hồi trong vòng 24 giờ.', style: serif(11.5, color: T.n600)),
        ],
      ),
    );
  }
}

// 43 · Đồng bộ offline (Sync queue).
class S43 extends StatelessWidget {
  const S43({super.key});
  @override
  Widget build(BuildContext context) {
    Widget item(String action, String entity, {bool synced = false}) => Opacity(
          opacity: synced ? 0.6 : 1,
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 12),
            decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: T.n300, width: 1))),
            child: Row(children: [
              PhosphorIcon(synced ? PhosphorIconsDuotone.checkCircle : PhosphorIconsDuotone.clockCountdown, size: 20, color: synced ? T.green : T.red),
              const SizedBox(width: 12),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(action, style: serif(14.5, weight: FontWeight.w600)),
                Text(entity, style: serif(11.5, color: T.n600)),
              ])),
            ]),
          ),
        );
    return Screen(
      masthead: Masthead(kicker: 'ĐỒNG BỘ · UC-31', title: 'Đồng bộ offline', back: true, onBack: () => go(context, 's44')),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Panel(
            bg: T.redTint,
            border: T.red,
            child: Row(children: [
              PhosphorIcon(PhosphorIconsDuotone.cloudSlash, size: 22, color: T.red),
              const SizedBox(width: 12),
              Expanded(child: Text('Đang ngoại tuyến — 3 thay đổi đang chờ đẩy lên máy chủ.', style: serif(13, color: T.redDeep, height: 1.45))),
            ]),
          ),
          const SectionLabel('HÀNG ĐỢI GHI'),
          item('Ghi nhận đã uống Insulin', 'dose_log · tạo offline'),
          item('Cập nhật hồ sơ dị ứng', 'health_profile · tạo offline'),
          item('Đổi giờ nhắc', 'reminder · 19:00 → 19:30'),
          item('Ghi nhận đã uống Metformin', 'dose_log · đã đồng bộ', synced: true),
          const SectionLabel('THIẾT BỊ CỦA BẠN'),
          const InkRule(bottom: 4),
          HairlineRow(leading: PhosphorIcon(PhosphorIconsDuotone.house, size: 20, color: T.n700), title: 'Android này', subtitle: 'Samsung A54', trailing: const Tag('Chờ sync', bg: T.redTint, fg: T.red)),
          HairlineRow(leading: PhosphorIcon(PhosphorIconsDuotone.house, size: 20, color: T.n700), title: 'Phiên web', subtitle: 'Chrome · máy tính', trailing: const Tag('Mới nhất 12:58')),
          const SizedBox(height: 12),
          Text('Báo thức đã tắt trên thiết bị khác qua FCM im lặng (UC-38).', style: serif(11.5, color: T.n600, height: 1.45)),
          const SizedBox(height: 20),
          PrimaryButton('Thử đồng bộ ngay', onTap: () => go(context, 's14')),
          const SizedBox(height: 12),
          Text('Xung đột giải quyết theo nguyên tắc ghi sau thắng (last-write-wins).', style: serif(11, color: T.n600, height: 1.45)),
        ],
      ),
    );
  }
}

// 44 · Cài đặt (Settings). Tab: Tôi. (No vitals entry per requirement.)
class S44 extends StatelessWidget {
  const S44({super.key});
  @override
  Widget build(BuildContext context) {
    return Screen(
      tab: 's07',
      masthead: Masthead(kicker: 'CÀI ĐẶT · UC-49', title: 'Cài đặt', back: true, onBack: () => go(context, 's07')),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SectionLabel('THÔNG BÁO TUỲ CHỌN · UC-49'),
          const ToggleRow(title: 'Báo thức uống thuốc', rationale: 'Chạy cả khi không có mạng.', value: true),
          const ToggleRow(title: 'Cảnh báo bỏ liều cho chủ nhóm', rationale: 'Báo nếu thành viên bỏ liều sau 30 phút.', value: true),
          const ToggleRow(title: 'Tin nhắn tư vấn không bắt buộc', rationale: 'Nhắc đọc tin nhắn dược sĩ chưa xem.', value: true),
          const ToggleRow(title: 'Khuyến mãi & mẹo hằng ngày', value: false),
          const SectionLabel('THÔNG BÁO BẮT BUỘC'),
          const InkRule(bottom: 12),
          Panel(
            bg: T.greenTint,
            border: T.green,
            child: Text('Thông báo bảo mật, trạng thái gói dịch vụ và trạng thái phiên tư vấn luôn được gửi '
                'và không thể tắt.',
                style: serif(12.5, color: T.n800, height: 1.45)),
          ),
          const SectionLabel('ỨNG DỤNG'),
          HairlineRow(title: 'Ngôn ngữ', trailing: Text('Tiếng Việt · EN', style: serif(13, color: T.n600)), chevron: true),
          HairlineRow(title: 'Cỡ chữ', trailing: Text('Lớn', style: serif(13, color: T.n600)), chevron: true),
          HairlineRow(title: 'Đồng bộ & dữ liệu offline', trailing: const Tag('3 chờ', bg: T.redTint, fg: T.red), chevron: true, onTap: () => go(context, 's43')),
          HairlineRow(title: 'Khiếu nại', chevron: true, onTap: () => go(context, 's42')),
          HairlineRow(title: 'Quyền ứng dụng', chevron: true, onTap: () => go(context, 's06')),
          const SectionLabel('TÀI KHOẢN'),
          HairlineRow(title: 'Gói dịch vụ', subtitle: 'Gold Health · còn 18 ngày · UC-51/53', chevron: true, onTap: () => go(context, 's39')),
          HairlineRow(title: 'Tài khoản & bảo mật', subtitle: 'Mật khẩu, Google, xuất/xoá dữ liệu', chevron: true, onTap: () => go(context, 's53')),
          HairlineRow(title: 'Điều khoản & quyền riêng tư', chevron: true, onTap: () => go(context, 's47')),
          const SizedBox(height: 24),
          // UC-09 · đăng xuất, thu hồi phiên và access token. Không có
          // supabaseReady thì đây là bản tap-through, chưa có phiên nào để huỷ.
          SecondaryButton('Đăng xuất', border: T.red, text: T.red, onTap: () async {
            if (supabaseReady) await signOut();
            toast('Đã đăng xuất.');
            if (context.mounted) goRoot(context, 's02');
          }),
          const SizedBox(height: 16),
          Center(child: Text('v1.0 · Prototype · Khoá/mở khoá tài khoản, duyệt dược sĩ và thống kê là chức năng admin web.', textAlign: TextAlign.center, style: serif(11, color: T.n600, height: 1.45))),
        ],
      ),
    );
  }
}
