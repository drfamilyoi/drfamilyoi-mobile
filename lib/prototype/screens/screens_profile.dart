// Groups B & C — Hồ sơ, Sức khỏe, Gia đình (screens 07–13).
import 'package:flutter/material.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import '../design.dart';

// 07 · Hồ sơ của tôi (Profile). Tab: Tôi. (Vitals link removed per requirement.)
class S07 extends StatelessWidget {
  const S07({super.key});
  @override
  Widget build(BuildContext context) {
    return Screen(
      tab: 's07',
      masthead: const Masthead(kicker: 'HỒ SƠ · DFOI-03', title: 'Hồ sơ của tôi'),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Avatar('NL', size: 74),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Nguyễn Thị Lan', style: serif(21, weight: FontWeight.w600)),
                    const SizedBox(height: 6),
                    microLabel('ID #AD-10482', color: T.green, size: 10),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          SecondaryButton('Chỉnh sửa hồ sơ', onTap: () => go(context, 's08')),
          const SectionLabel('THÔNG TIN CÁ NHÂN'),
          _kv('Số điện thoại', '+84 912 345 678'),
          _kv('Ngày sinh', '12/05/1957'),
          _kv('Giới tính', 'Nữ'),
          _kv('Địa chỉ', 'Quận 3, TP.HCM'),
          const SectionLabel('SỨC KHỎE'),
          HairlineRow(title: 'Hồ sơ sức khỏe', chevron: true, onTap: () => go(context, 's09')),
          HairlineRow(title: 'Chỉ số sức khỏe', subtitle: 'Huyết áp, đường huyết · UC-34', chevron: true, onTap: () => go(context, 's40')),
          HairlineRow(title: 'Nhật ký uống thuốc', subtitle: '86% tuân thủ 7 ngày qua · UC-32', chevron: true, onTap: () => go(context, 's49')),
          const SectionLabel('KHÁC'),
          HairlineRow(title: 'Lịch sử tư vấn', subtitle: '6 phiên đã hoàn tất', chevron: true, onTap: () => go(context, 's51')),
          HairlineRow(title: 'Ví & giao dịch', chevron: true, onTap: () => go(context, 's39')),
          HairlineRow(title: 'Cài đặt', chevron: true, onTap: () => go(context, 's44')),
        ],
      ),
    );
  }

  Widget _kv(String k, String v) => Container(
        padding: const EdgeInsets.symmetric(vertical: 12),
        decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: T.n300, width: 1))),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(k, style: serif(13.5, color: T.n700)),
            Text(v, style: serif(14.5, weight: FontWeight.w600)),
          ],
        ),
      );
}

// 08 · Sửa hồ sơ & avatar.
class S08 extends StatelessWidget {
  const S08({super.key});
  @override
  Widget build(BuildContext context) {
    return Screen(
      masthead: Masthead(kicker: 'CHỈNH SỬA', title: 'Sửa hồ sơ', back: true, onBack: () => go(context, 's07')),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Center(
            child: Column(
              children: [
                Stack(
                  clipBehavior: Clip.none,
                  children: [
                    const Avatar('NL', size: 88),
                    Positioned(
                      right: -2,
                      bottom: -2,
                      child: Container(
                        width: 30,
                        height: 30,
                        decoration: const BoxDecoration(color: T.green, shape: BoxShape.circle),
                        child: Icon(PhosphorIconsDuotone.camera, size: 16, color: T.ground),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                microLabel('TẢI LÊN CLOUD STORAGE', color: T.n600, size: 10),
              ],
            ),
          ),
          const SizedBox(height: 28),
          const UnderlineField('Họ và tên', 'Nguyễn Thị Lan', focused: true),
          const SizedBox(height: 20),
          const UnderlineField('Số điện thoại', '+84 912 345 678'),
          const SizedBox(height: 20),
          const UnderlineField('Ngày sinh', '12/05/1957'),
          const SizedBox(height: 20),
          microLabel('GIỚI TÍNH', color: T.n600, size: 10),
          const SizedBox(height: 10),
          Row(children: [
            Expanded(child: Chip2('Nam')),
            const SizedBox(width: 10),
            Expanded(child: Chip2('Nữ', selected: true)),
            const SizedBox(width: 10),
            Expanded(child: Chip2('Khác')),
          ]),
          const SizedBox(height: 28),
          PrimaryButton('Lưu thay đổi', onTap: () => go(context, 's07')),
        ],
      ),
    );
  }
}

// 09 · Hồ sơ sức khỏe (Health record).
class S09 extends StatelessWidget {
  const S09({super.key});
  @override
  Widget build(BuildContext context) {
    Widget stat(String label, String value, String unit, {Color color = T.ink}) => Container(
          color: T.ground,
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              microLabel(label, color: T.n600, size: 10),
              const SizedBox(height: 8),
              RichText(
                text: TextSpan(children: [
                  TextSpan(text: value, style: serif(25, weight: FontWeight.w600, color: color)),
                  TextSpan(text: ' $unit', style: serif(12, color: T.n600)),
                ]),
              ),
            ],
          ),
        );
    Widget tag(String t, {bool severe = false}) => Tag(t, bg: severe ? T.redTint2 : T.redTint, fg: severe ? T.redDeeper : T.redDeep);
    return Screen(
      masthead: Masthead(kicker: 'SỨC KHỎE · DFOI-04', title: 'Hồ sơ sức khỏe', back: true, onBack: () => go(context, 's07'), trailing: 'JSON'),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            color: T.n300,
            child: Column(children: [
              Row(children: [
                Expanded(child: stat('NHÓM MÁU', 'O+', '', color: T.green)),
                Container(width: 1, height: 76, color: T.n300),
                Expanded(child: stat('CHIỀU CAO', '158', 'cm')),
              ]),
              Container(height: 1, color: T.n300),
              Row(children: [
                Expanded(child: stat('CÂN NẶNG', '54', 'kg')),
                Container(width: 1, height: 76, color: T.n300),
                Expanded(child: stat('BMI', '21.6', '')),
              ]),
            ]),
          ),
          SectionLabel('TIỀN SỬ DỊ ỨNG · 3', color: T.red),
          Wrap(spacing: 8, runSpacing: 8, children: [
            tag('Penicillin · Cao', severe: true),
            tag('Aspirin · Trung bình'),
            tag('Tôm cua · Cao', severe: true),
          ]),
          const SectionLabel('BỆNH MÃN TÍNH', color: T.green),
          Wrap(spacing: 8, runSpacing: 8, children: const [
            Tag('Đái tháo đường type 2'),
            Tag('Tăng huyết áp'),
          ]),
          const SectionLabel('LƯU TRỮ'),
          Text('Hồ sơ lưu dạng JSON linh hoạt (health_profile.allergies[]) và là nguồn cho kiểm tra xung đột RAG (DFOI-11).',
              style: serif(12.5, color: T.n700, height: 1.5)),
          const SizedBox(height: 24),
          PrimaryButton('Thêm bản ghi sức khỏe', onTap: () => go(context, 's10')),
        ],
      ),
    );
  }
}

// 10 · Thêm dị ứng (Add record).
class S10 extends StatefulWidget {
  const S10({super.key});
  @override
  State<S10> createState() => _S10State();
}

class _S10State extends State<S10> {
  int seg = 0;
  int sev = 2;
  @override
  Widget build(BuildContext context) {
    Widget suggestion(String bold, String rest, String cls) => Container(
          padding: const EdgeInsets.symmetric(vertical: 11),
          decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: T.n300, width: 1))),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              RichText(
                text: TextSpan(children: [
                  TextSpan(text: bold, style: serif(15, weight: FontWeight.w700)),
                  TextSpan(text: rest, style: serif(15, color: T.n800)),
                ]),
              ),
              Text(cls, style: serif(11.5, color: T.n600)),
            ],
          ),
        );
    Widget severity(int i, String label) => GestureDetector(
          onTap: () => setState(() => sev = i),
          behavior: HitTestBehavior.opaque,
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 13),
            decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: T.ink, width: 1))),
            child: Row(children: [
              Icon(sev == i ? PhosphorIconsDuotone.radioButton : PhosphorIconsDuotone.circle,
                  size: 20, color: sev == i ? T.red : T.n400),
              const SizedBox(width: 10),
              Text(label, style: serif(15, weight: sev == i ? FontWeight.w700 : FontWeight.w400, color: sev == i ? T.red : T.ink)),
            ]),
          ),
        );
    return Screen(
      masthead: Masthead(kicker: 'BẢN GHI', title: 'Thêm bản ghi', back: true, onBack: () => go(context, 's09')),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Segmented(const ['Dị ứng', 'Bệnh mãn tính'], selected: seg, onTap: (i) => setState(() => seg = i)),
          const SizedBox(height: 22),
          UnderlineField('Hoạt chất / tác nhân', 'Ceph|',
              focused: true, suffix: Icon(PhosphorIconsDuotone.magnifyingGlass, size: 18, color: T.n500)),
          const SizedBox(height: 12),
          suggestion('Ceph', 'alexin', 'Cephalosporin'),
          suggestion('Ceph', 'triaxone', 'Cephalosporin'),
          const SizedBox(height: 10),
          Text('Chọn đúng hoạt chất — nhập tự do sẽ làm sai kiểm tra xung đột.', style: serif(11.5, color: T.red, height: 1.45)),
          const SectionLabel('MỨC ĐỘ'),
          severity(0, 'Nhẹ'),
          severity(1, 'Trung bình'),
          severity(2, 'Cao'),
          const SizedBox(height: 24),
          PrimaryButton('Lưu vào hồ sơ', onTap: () => go(context, 's09')),
        ],
      ),
    );
  }
}

// 11 · Gia đình (Family list). Tab: Gia đình.
class S11 extends StatelessWidget {
  const S11({super.key});
  @override
  Widget build(BuildContext context) {
    return Screen(
      tab: 's11',
      masthead: const Masthead(kicker: 'GIA ĐÌNH · DFOI-05', title: 'Gia đình', trailing: '3 người'),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Liên kết người thân để cùng theo dõi và nhắc thuốc.', style: serif(14, color: T.n800, height: 1.5)),
          const SizedBox(height: 8),
          HairlineRow(
            leading: const Avatar('TH'),
            title: 'Trần Văn Hùng',
            subtitle: 'Con trai · +84 903 111 222',
            trailing: const Tag('Caregiver'),
          ),
          HairlineRow(
            leading: const Avatar('NM'),
            title: 'Nguyễn Minh',
            subtitle: 'Con gái · +84 903 333 444',
            trailing: const Tag('Chỉ xem', bg: T.n200, fg: T.n700),
          ),
          HairlineRow(
            leading: const Avatar('PT', fill: T.redTint2, border: T.redTint2, text: T.redDeep),
            title: 'Phạm Thảo',
            subtitle: 'Chờ xác nhận lời mời · 2 ngày',
            trailing: const Tag('Chờ', bg: T.redTint, fg: T.red),
          ),
          const SizedBox(height: 20),
          SecondaryButton('Quản lý nhóm gia đình', onTap: () => go(context, 's52')),
          const SizedBox(height: 12),
          SecondaryButton('Quản lý quyền Caregiver', onTap: () => go(context, 's13')),
          const SizedBox(height: 16),
          Panel(
            bg: T.greenTint,
            border: T.green,
            child: Row(children: [
              Expanded(child: Text('Chuyển sang chế độ Người nhà để theo dõi cho người thân.', style: serif(13.5, color: T.n800, height: 1.45))),
              GestureDetector(onTap: () => go(context, 's16'), child: Icon(PhosphorIconsDuotone.arrowRight, color: T.green)),
            ]),
          ),
          const SizedBox(height: 20),
          PrimaryButton('Thêm thành viên', onTap: () => go(context, 's12')),
        ],
      ),
    );
  }
}

// 12 · Thêm bằng QR / SĐT.
class S12 extends StatelessWidget {
  const S12({super.key});
  @override
  Widget build(BuildContext context) {
    return Screen(
      masthead: Masthead(kicker: 'MỜI', title: 'Thêm thành viên', back: true, onBack: () => go(context, 's11')),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Center(
            child: Container(
              width: 196,
              height: 196,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(color: Colors.white, border: Border.all(color: T.ink, width: 1)),
              child: Container(
                color: const Color(0xFFF7F7F7),
                child: Icon(PhosphorIconsDuotone.qrCode, size: 96, color: T.ink),
              ),
            ),
          ),
          const SizedBox(height: 12),
          Center(child: Text('Mã của bạn · AD-10482', style: serif(13, color: T.n700))),
          const SizedBox(height: 8),
          Center(child: Text('Cho người thân quét mã này để gửi lời mời.', style: serif(12.5, color: T.n600))),
          const SizedBox(height: 22),
          const LabeledDivider('hoặc'),
          const SizedBox(height: 22),
          const UnderlineField('Số điện thoại người thân', '903 111 222', focused: true),
          const SectionLabel('QUAN HỆ'),
          Wrap(spacing: 10, runSpacing: 10, children: [
            Chip2('Con trai', selected: true),
            Chip2('Con gái'),
            Chip2('Vợ/chồng'),
            Chip2('Khác'),
          ]),
          const SizedBox(height: 28),
          PrimaryButton('Gửi lời mời', onTap: () => go(context, 's13')),
        ],
      ),
    );
  }
}

// 13 · Quyền Caregiver.
class S13 extends StatelessWidget {
  const S13({super.key});
  @override
  Widget build(BuildContext context) {
    return Screen(
      masthead: Masthead(kicker: 'PHÂN QUYỀN', title: 'Quyền Caregiver', back: true, onBack: () => go(context, 's11')),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            const Avatar('TH', size: 46),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Trần Văn Hùng', style: serif(16.5, weight: FontWeight.w600)),
                  const SizedBox(height: 3),
                  Text('Xác nhận 02/08/2026', style: serif(12, color: T.n600)),
                ],
              ),
            ),
          ]),
          const InkRule(top: 14),
          const ToggleRow(title: 'Xem lịch hôm nay', rationale: 'Xem các liều thuốc trong ngày.', value: true),
          const ToggleRow(title: 'Nhận cảnh báo chéo qua FCM', rationale: 'Báo nếu bỏ liều sau 30 phút.', value: true),
          const ToggleRow(title: 'Sửa đơn thuốc', rationale: 'Mặc định tắt để bảo vệ dữ liệu.', value: false),
          const ToggleRow(title: 'Xem hồ sơ sức khỏe', rationale: 'Nhóm máu, dị ứng, bệnh mãn tính.', value: true),
          const SizedBox(height: 16),
          Panel(
            bg: T.redTint,
            border: T.red,
            child: Row(children: [
              Icon(PhosphorIconsDuotone.warning, size: 20, color: T.red),
              const SizedBox(width: 10),
              Expanded(child: Text('Người được cấp quyền sẽ thấy dữ liệu sức khỏe nhạy cảm. Chỉ cấp cho người tin cậy.', style: serif(12.5, color: T.redDeep, height: 1.45))),
            ]),
          ),
          const SizedBox(height: 24),
          PrimaryButton('Xác nhận quyền', onTap: () => go(context, 's11')),
        ],
      ),
    );
  }
}
