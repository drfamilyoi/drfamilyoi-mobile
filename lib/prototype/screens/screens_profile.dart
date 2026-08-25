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
      masthead: const Masthead(kicker: 'HỒ SƠ · UC-13', title: 'Hồ sơ của tôi'),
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
          HairlineRow(title: 'Chỉ số sức khỏe', subtitle: 'Huyết áp, đường huyết · UC-30', chevron: true, onTap: () => go(context, 's40')),
          HairlineRow(title: 'Nhật ký uống thuốc', subtitle: '86% tuân thủ 7 ngày qua · UC-36', chevron: true, onTap: () => go(context, 's49')),
          const SectionLabel('KHÁC'),
          HairlineRow(title: 'Lịch hẹn & lịch sử tư vấn', subtitle: '1 lịch sắp tới · 6 phiên đã xong · UC-74', chevron: true, onTap: () => go(context, 's51')),
          HairlineRow(title: 'Gói dịch vụ', subtitle: 'Gold Health · còn 18 ngày · UC-51/53', chevron: true, onTap: () => go(context, 's39')),
          HairlineRow(title: 'Đăng ký làm dược sĩ', subtitle: 'Nộp chứng chỉ hành nghề & thông tin nhận tiền · UC-15', chevron: true, onTap: () => go(context, 's54')),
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
      masthead: Masthead(kicker: 'CHỈNH SỬA · UC-14', title: 'Sửa hồ sơ', back: true, onBack: () => go(context, 's07')),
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
      masthead: Masthead(kicker: 'SỨC KHỎE · UC-28', title: 'Hồ sơ sức khỏe', back: true, onBack: () => go(context, 's07'), trailing: 'JSON'),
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
          Text('Hồ sơ lưu dạng JSON linh hoạt (health_profile.allergies[]) và là nguồn cho kiểm tra xung đột RAG (UC-46).',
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
      masthead: Masthead(kicker: 'BẢN GHI · UC-29', title: 'Thêm bản ghi', back: true, onBack: () => go(context, 's09')),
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

// 11 · Nhóm gia đình (UC-20 xem thành viên & tình trạng tuân thủ). Tab: Gia đình.
// Một người có thể làm chủ nhiều nhóm (BR-16) nhưng chỉ là thành viên của đúng một nhóm (BR-17).
class S11 extends StatefulWidget {
  const S11({super.key});
  @override
  State<S11> createState() => _S11State();
}

class _S11State extends State<S11> {
  int group = 0;

  // (tên nhóm, vai trò chủ nhóm?, hạn mức, số người, trạng thái)
  static const _groups = [
    ('Gia đình bà Lan', true, 7, 4, 'active'),
    ('Nhà Quận 3', true, 7, 6, 'frozen'),
    ('Nhà anh Hùng', false, 5, 5, 'member'),
  ];

  @override
  Widget build(BuildContext context) {
    final (name, host, cap, count, state) = _groups[group];
    final frozen = state == 'frozen';
    return Screen(
      tab: 's11',
      masthead: Masthead(kicker: 'NHÓM · UC-20', title: 'Gia đình', trailing: '$count/$cap NGƯỜI'),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            height: 36,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: _groups.length,
              separatorBuilder: (_, __) => const SizedBox(width: 10),
              itemBuilder: (_, i) => Chip2(_groups[i].$1,
                  selected: i == group, onTap: () => setState(() => group = i)),
            ),
          ),
          const SizedBox(height: 16),
          Row(children: [
            Expanded(child: Text(name, style: serif(20, weight: FontWeight.w600))),
            Tag(host ? 'Chủ nhóm' : 'Thành viên',
                bg: host ? T.greenTint : T.n200, fg: host ? T.green : T.n700),
          ]),
          const SizedBox(height: 6),
          Text(
              frozen
                  ? 'Đang đóng băng · $count người · cần gói Gia đình hoặc Gold để mở lại'
                  : (cap == 5
                      ? 'Gói Miễn phí · tối đa 5 người kể cả chủ nhóm'
                      : 'Gói Gold Health · tối đa 7 người kể cả chủ nhóm'),
              style: serif(12.5, color: frozen ? T.red : T.n700, height: 1.45)),
          if (frozen) ...[
            const SizedBox(height: 14),
            Panel(
              bg: T.redTint,
              border: T.red,
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Nhóm này bị đóng băng từ khi gói hết hạn. Dữ liệu và danh sách thành viên vẫn được giữ. '
                    'Thành viên vẫn có thể rời nhóm.',
                    style: serif(12.5, color: T.redDeep, height: 1.45)),
                const SizedBox(height: 10),
                GestureDetector(
                  onTap: () => go(context, 's38'),
                  child: Text('Gia hạn gói để mở lại nhóm →',
                      style: serif(13, weight: FontWeight.w600, color: T.red)),
                ),
              ]),
            ),
          ],
          const SectionLabel('THÀNH VIÊN & TUÂN THỦ'),
          const InkRule(bottom: 4),
          _member(context, 'NL', 'Nguyễn Thị Lan', 'Chủ nhóm · 68 tuổi', '94%', T.green, frozen),
          _member(context, 'TH', 'Trần Văn Hùng', 'Con trai · 41 tuổi', '88%', T.green, frozen),
          _member(context, 'NM', 'Nguyễn Minh', 'Con gái · 37 tuổi', '61%', T.red, frozen),
          if (count > 3)
            _member(context, 'PT', 'Phạm Thảo', 'Con dâu · tham gia 02/08', '—', T.n500, frozen, locked: frozen),
          const SizedBox(height: 18),
          if (host) ...[
            PrimaryButton(frozen ? 'Nhóm đang đóng băng — không mời được' : 'Mời thành viên',
                color: frozen ? T.n400 : T.green,
                onTap: frozen ? null : () => go(context, 's12')),
            const SizedBox(height: 12),
            SecondaryButton('Tổng quan thuốc cả nhóm', onTap: () => go(context, 's16')),
            const SizedBox(height: 12),
          ],
          SecondaryButton('Quản lý nhóm gia đình', onTap: () => go(context, 's52')),
          const SizedBox(height: 16),
          Panel(
            bg: T.greenTint,
            border: T.green,
            child: Text(
                host
                    ? 'Chủ nhóm xem được lịch thuốc, tình trạng tuân thủ và cảnh báo bỏ liều của thành viên trong nhóm đang hoạt động.'
                    : 'Bạn chỉ có thể là thành viên của một nhóm. Muốn tham gia nhóm khác, hãy rời nhóm này trước.',
                style: serif(13, color: T.n800, height: 1.45)),
          ),
        ],
      ),
    );
  }

  Widget _member(BuildContext context, String initials, String name, String rel, String pct, Color color,
          bool frozen, {bool locked = false}) =>
      Opacity(
        opacity: locked ? 0.5 : 1,
        child: HairlineRow(
          leading: Avatar(initials),
          title: name,
          subtitle: locked ? '$rel · bị khoá do vượt hạn mức gói' : rel,
          trailing: Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Text(pct, style: serif(15.5, weight: FontWeight.w700, color: color)),
            Text('tuân thủ 30 ngày', style: serif(10.5, color: T.n600)),
          ]),
          chevron: true,
          onTap: () => go(context, 's13'),
        ),
      );
}

// 12 · Mời vào nhóm bằng link / QR (UC-21), thu hồi ở UC-22.
class S12 extends StatelessWidget {
  const S12({super.key});
  @override
  Widget build(BuildContext context) {
    return Screen(
      masthead: Masthead(kicker: 'MỜI · UC-21', title: 'Mời thành viên', back: true, onBack: () => go(context, 's11')),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Expanded(child: Text('Gia đình bà Lan', style: serif(18, weight: FontWeight.w600))),
            const Tag('4/7 người'),
          ]),
          const SizedBox(height: 6),
          Text('Lời mời gắn với đúng nhóm này. Người nhận chỉ tham gia được nếu nhóm còn chỗ.',
              style: serif(12.5, color: T.n700, height: 1.45)),
          const SizedBox(height: 22),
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
          Center(child: Text('Mã QR mời đã được tạo. Mã có hiệu lực trong 24 giờ.', style: serif(12.5, color: T.n700))),
          const SizedBox(height: 22),
          const LabeledDivider('hoặc'),
          const SizedBox(height: 22),
          microLabel('LIÊN KẾT MỜI', color: T.n600, size: 10),
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(border: Border.all(color: T.n400, width: 1)),
            child: Row(children: [
              Expanded(child: Text('drfamilyoi.vn/join/AD-10482-XK9', style: serif(13.5))),
              Icon(PhosphorIconsDuotone.copy, size: 20, color: T.green),
            ]),
          ),
          const SizedBox(height: 8),
          Text('Hết hạn sau 23:14 · chưa ai dùng', style: serif(11.5, color: T.n600)),
          const SizedBox(height: 24),
          PrimaryButton('Chia sẻ liên kết mời', onTap: () => go(context, 's11')),
          const SizedBox(height: 12),
          SecondaryButton('Thu hồi lời mời này', border: T.red, text: T.red, onTap: () => go(context, 's52')),
          const SizedBox(height: 14),
          Text('Thu hồi trước khi có người chấp nhận sẽ vô hiệu hoá cả mã QR lẫn liên kết.',
              style: serif(11.5, color: T.n600, height: 1.45)),
        ],
      ),
    );
  }
}

// 13 · Tuân thủ của thành viên (UC-27) — tỉ lệ, xu hướng, đúng giờ / trễ / bỏ / bỏ qua.
class S13 extends StatefulWidget {
  const S13({super.key});
  @override
  State<S13> createState() => _S13State();
}

class _S13State extends State<S13> {
  int period = 1; // 0 = 7 ngày, 1 = 30 ngày, 2 = 90 ngày

  @override
  Widget build(BuildContext context) {
    final pct = ['91%', '88%', '84%'][period];
    final counts = [
      ['19', '2', '1', '0'],
      ['79', '6', '4', '1'],
      ['232', '19', '14', '5'],
    ][period];
    Widget stat(String label, String value, Color color) => Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(value, style: serif(24, weight: FontWeight.w700, color: color, height: 1.1)),
            const SizedBox(height: 3),
            microLabel(label, color: T.n600, size: 9.5),
          ]),
        );
    return Screen(
      masthead: Masthead(
          kicker: 'TUÂN THỦ · UC-27', title: 'Tuân thủ thành viên', back: true, onBack: () => go(context, 's11')),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            const Avatar('TH', size: 46),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Trần Văn Hùng', style: serif(16.5, weight: FontWeight.w600)),
                const SizedBox(height: 3),
                Text('Gia đình bà Lan · tham gia 02/08/2026', style: serif(12, color: T.n600)),
              ]),
            ),
          ]),
          const SizedBox(height: 18),
          Segmented(const ['7 ngày', '30 ngày', '90 ngày'],
              selected: period, onTap: (i) => setState(() => period = i)),
          const SizedBox(height: 22),
          Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Text(pct, style: serif(52, weight: FontWeight.w700, height: 0.95, color: T.green)),
            const SizedBox(width: 12),
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text('liều uống đúng giờ', style: serif(13.5, color: T.n700)),
            ),
          ]),
          const InkRule(top: 18, bottom: 16),
          Row(children: [
            stat('ĐÚNG GIỜ', counts[0], T.green),
            stat('UỐNG TRỄ', counts[1], T.greenMid),
            stat('BỎ LIỀU', counts[2], T.red),
            stat('BỎ QUA', counts[3], T.n600),
          ]),
          const SectionLabel('XU HƯỚNG THEO TUẦN'),
          SizedBox(
            height: 96,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                for (final (i, (label, h)) in const [
                  ('T1', 44.0),
                  ('T2', 58.0),
                  ('T3', 36.0),
                  ('T4', 64.0),
                  ('T5', 70.0),
                ].indexed)
                  Expanded(
                    child: Column(mainAxisAlignment: MainAxisAlignment.end, children: [
                      Container(
                          height: h,
                          margin: const EdgeInsets.symmetric(horizontal: 6),
                          color: i == 2 ? T.red : T.green),
                      const SizedBox(height: 6),
                      Text(label, style: serif(10.5, color: T.n600)),
                    ]),
                  ),
              ],
            ),
          ),
          const SectionLabel('LIỀU BỎ LỠ GẦN ĐÂY'),
          const InkRule(bottom: 4),
          HairlineRow(
              title: 'Insulin Mixtard · 12:00',
              subtitle: '22/08 · không xác nhận sau 30 phút — bạn đã nhận cảnh báo'),
          HairlineRow(title: 'Metformin 500mg · 19:00', subtitle: '18/08 · bỏ liều'),
          const SizedBox(height: 20),
          SecondaryButton('Xem tổng quan thuốc cả nhóm', onTap: () => go(context, 's16')),
        ],
      ),
    );
  }
}

// 54 · Đăng ký làm dược sĩ (UC-15) — chứng chỉ + thông tin nhận tiền, chờ Admin duyệt (BR-14/15).
class S54 extends StatefulWidget {
  const S54({super.key});
  @override
  State<S54> createState() => _S54State();
}

class _S54State extends State<S54> {
  bool agree = false;

  @override
  Widget build(BuildContext context) {
    Widget upload(String title, String sub, IconData icon, {bool done = false}) => HairlineRow(
          leading: Icon(icon, size: 22, color: done ? T.green : T.n500),
          title: title,
          subtitle: sub,
          trailing: done
              ? const Tag('Đã tải lên')
              : Icon(PhosphorIconsDuotone.uploadSimple, size: 20, color: T.green),
        );
    return Screen(
      masthead: Masthead(
          kicker: 'DƯỢC SĨ · UC-15', title: 'Đăng ký làm dược sĩ', back: true, onBack: () => go(context, 's07')),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Panel(
            bg: T.greenTint,
            border: T.green,
            child: Text('Trong khi hồ sơ ở trạng thái Chờ duyệt, bạn vẫn là Người dùng và chưa dùng được các '
                'tính năng dược sĩ. Admin duyệt cả chứng chỉ hành nghề lẫn thông tin nhận tiền.',
                style: serif(12.5, color: T.n800, height: 1.45)),
          ),
          const SectionLabel('CHỨNG CHỈ HÀNH NGHỀ'),
          const InkRule(bottom: 4),
          upload('Chứng chỉ hành nghề dược', 'CCHN-2019-04412.pdf · 1.2 MB', PhosphorIconsDuotone.certificate,
              done: true),
          upload('Bằng cấp / văn bằng chuyên môn', 'Ảnh hoặc PDF, tối đa 5 MB', PhosphorIconsDuotone.graduationCap),
          const SizedBox(height: 14),
          const UnderlineField('Chuyên môn', 'Dược lâm sàng'),
          const SizedBox(height: 18),
          const UnderlineField('Số năm kinh nghiệm', '6'),
          const SectionLabel('THÔNG TIN NHẬN TIỀN'),
          const InkRule(bottom: 12),
          const UnderlineField('Ngân hàng', 'Vietcombank'),
          const SizedBox(height: 18),
          const UnderlineField('Số tài khoản', '0071 0004 12345'),
          const SizedBox(height: 18),
          const UnderlineField('Chủ tài khoản', 'NGUYEN THI LAN'),
          const SizedBox(height: 18),
          upload('Ảnh mã QR nhận tiền', 'qr-vietcombank.png · 320 KB', PhosphorIconsDuotone.qrCode, done: true),
          const SizedBox(height: 18),
          Panel(
            bg: T.greenTint,
            border: T.green,
            child: Text('Thù lao dược sĩ tính 500₫ cho mỗi phút kết nối trọn vẹn của cuộc gọi thoại/video. '
                'Phần giây lẻ và hoạt động nhắn tin không được tính. Admin chuyển khoản thủ công vào ngày 5 '
                'hằng tháng cho các cuộc gọi của tháng trước.',
                style: serif(12.5, color: T.n800, height: 1.45)),
          ),
          const SizedBox(height: 16),
          GestureDetector(
            onTap: () => setState(() => agree = !agree),
            behavior: HitTestBehavior.opaque,
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Icon(agree ? PhosphorIconsDuotone.checkSquare : PhosphorIconsDuotone.square,
                  size: 20, color: T.green),
              const SizedBox(width: 9),
              Expanded(
                  child: Text('Tôi cam kết thông tin và giấy tờ nộp lên là chính xác.',
                      style: serif(13, color: T.n800, height: 1.45))),
            ]),
          ),
          const SizedBox(height: 16),
          PrimaryButton('Gửi hồ sơ đăng ký',
              color: agree ? T.green : T.n400, onTap: agree ? () => go(context, 's07') : null),
          const SizedBox(height: 12),
          Text('Hồ sơ bị từ chối vẫn giữ nguyên tài khoản Người dùng và bạn sẽ nhận được thông báo lý do.',
              style: serif(11.5, color: T.n600, height: 1.45)),
        ],
      ),
    );
  }
}
