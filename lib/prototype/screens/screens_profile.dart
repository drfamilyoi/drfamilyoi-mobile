// Groups B & C — Hồ sơ, Sức khỏe, Gia đình (screens 07–13).
//
// S07/S08/S09 read and write Supabase when there is a session; without one they
// fall back to the original mockup content so the 55-screen tap-through still
// demos standalone. S10 ghi được dị ứng/bệnh mãn tính; S11–S13 vẫn là mockup.
import 'package:flutter/material.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import '../design.dart';
import '../../features/auth/auth_service.dart' show authErrorText;
import '../../features/profile/profile_service.dart';

// 10 · Thêm dị ứng (Add record).
class S10 extends StatefulWidget {
  const S10({super.key});
  @override
  State<S10> createState() => _S10State();
}

class _S10State extends State<S10> {
  int seg = 0;
  int sev = 2;
  final _agent = TextEditingController();
  bool _saving = false;
  String? _error;

  static const _severities = ['Nhẹ', 'Trung bình', 'Cao'];

  @override
  void dispose() {
    _agent.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final name = _agent.text.trim();
    if (name.isEmpty) {
      setState(() => _error = 'Vui lòng nhập hoạt chất hoặc tác nhân.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await addHealthRecord(
        key: seg == 0 ? 'allergies' : 'chronic',
        name: name,
        // Severity is an allergy field. A chronic condition carries none, and
        // storing one would show up as "Tăng huyết áp · Cao" on S09.
        severity: seg == 0 ? _severities[sev] : null,
      );
      if (mounted) go(context, 's09');
    } catch (e) {
      if (mounted) setState(() => _error = authErrorText(e));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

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
              focused: true,
              controller: profileLive ? _agent : null,
              suffix: Icon(PhosphorIconsDuotone.magnifyingGlass, size: 18, color: T.n500)),
          const SizedBox(height: 12),
          // ponytail: gợi ý vẫn là hai dòng cứng. Nối vào commercial_drugs khi
          // bảng tra cứu đó có policy đọc công khai (migrations/005).
          suggestion('Ceph', 'alexin', 'Cephalosporin'),
          suggestion('Ceph', 'triaxone', 'Cephalosporin'),
          const SizedBox(height: 10),
          Text('Chọn đúng hoạt chất — nhập tự do sẽ làm sai kiểm tra xung đột.', style: serif(11.5, color: T.red, height: 1.45)),
          // Mức độ chỉ áp dụng cho dị ứng.
          if (seg == 0) ...[
            const SectionLabel('MỨC ĐỘ'),
            for (final (i, s) in _severities.indexed) severity(i, s),
          ],
          if (_error != null) ...[
            const SizedBox(height: 18),
            Text(_error!, style: serif(13, color: T.red, height: 1.45)),
          ],
          const SizedBox(height: 24),
          PrimaryButton(_saving ? 'Đang lưu…' : 'Lưu vào hồ sơ',
              color: _saving ? T.n400 : T.green,
              onTap: _saving
                  ? null
                  : (profileLive ? _save : () => go(context, 's09'))),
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
