// Group A — Xác thực & Onboarding (screens 01–06, 45–48).
import 'package:flutter/material.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import '../design.dart';

// 01 · Khởi động (Splash) — whole screen tappable → 48.
class S01 extends StatelessWidget {
  const S01({super.key});
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: T.ground,
      body: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => go(context, 's48'),
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 34),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(height: 5, width: 64, color: T.ink, margin: const EdgeInsets.only(top: 24, bottom: 40)),
                const Spacer(flex: 2),
                microLabel('MEDICATION ADHERENCE · TELEHEALTH', color: T.green),
                const SizedBox(height: 20),
                Text('Dr\nFamilyOi',
                    style: serif(52, weight: FontWeight.w600, height: 0.96, spacing: -1.6)),
                const SizedBox(height: 20),
                Container(height: 1, width: 60, color: T.ink),
                const SizedBox(height: 16),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 250),
                  child: Text('Nhắc thuốc đúng giờ, cảnh báo an toàn và tư vấn dược sĩ — cho cả gia đình.',
                      style: serif(15, color: T.n800, height: 1.5)),
                ),
                const Spacer(flex: 3),
                Row(
                  children: [
                    Icon(PhosphorIconsDuotone.circleNotch, size: 17, color: T.green),
                    const SizedBox(width: 10),
                    Expanded(child: Text('Đang khởi tạo phiên Supabase Auth…', style: serif(12.5, color: T.n700))),
                  ],
                ),
                const SizedBox(height: 12),
                Stack(children: [
                  Container(height: 2, color: T.n300),
                  FractionallySizedBox(widthFactor: 0.64, child: Container(height: 2, color: T.green)),
                ]),
                const SizedBox(height: 12),
                Text('v1.0 · Prototype · Chạm để tiếp tục', style: serif(11.5, color: T.n600)),
                const SizedBox(height: 20),
                const GestureIndicator(),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// 02 · Đăng nhập (Sign in) — số điện thoại là danh tính duy nhất.
class S02 extends StatelessWidget {
  const S02({super.key});
  @override
  Widget build(BuildContext context) {
    return Screen(
      masthead: const Masthead(kicker: 'AUTHENTICATION · UC-05', title: 'Đăng nhập'),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Đăng nhập bằng số điện thoại đã đăng ký.', style: serif(14, color: T.n800, height: 1.5)),
          const SizedBox(height: 24),
          UnderlineField('Số điện thoại', '912 345 678',
              focused: true, prefix: Text('+84', style: serif(16, weight: FontWeight.w600, color: T.n700))),
          const SizedBox(height: 20),
          UnderlineField('Mật khẩu', '••••••••',
              suffix: Icon(PhosphorIconsDuotone.eye, size: 20, color: T.n500)),
          const SizedBox(height: 16),
          Row(
            children: [
              Icon(PhosphorIconsDuotone.checkSquare, size: 20, color: T.green),
              const SizedBox(width: 8),
              Text('Ghi nhớ đăng nhập', style: serif(13, color: T.n800)),
              const Spacer(),
              GestureDetector(
                onTap: () => go(context, 's04'),
                child: Text('Quên mật khẩu?',
                    style: serif(13, color: T.ink, decoration: TextDecoration.underline)),
              ),
            ],
          ),
          const SizedBox(height: 24),
          PrimaryButton('Đăng nhập', onTap: () => goRoot(context, 's14')),
          const SizedBox(height: 22),
          const LabeledDivider('hoặc'),
          const SizedBox(height: 20),
          // UC-06 · Login with Google.
          SecondaryButton('Tiếp tục với Google', onTap: () => goRoot(context, 's14')),
          const SizedBox(height: 28),
          Center(
            child: GestureDetector(
              onTap: () => go(context, 's05'),
              child: RichText(
                text: TextSpan(style: serif(13, color: T.n700), children: [
                  const TextSpan(text: 'Chưa có tài khoản? '),
                  TextSpan(text: 'Đăng ký ngay', style: serif(13, weight: FontWeight.w600, color: T.green)),
                ]),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// 03 · Xác thực OTP (UC-04). arg 'reset' → nhánh quên mật khẩu.
class S03 extends StatelessWidget {
  const S03({super.key});
  @override
  Widget build(BuildContext context) {
    final reset = routeArg(context) == 'reset';
    Widget box(String d, {bool active = false}) => Expanded(
          child: Container(
            height: 56,
            margin: const EdgeInsets.symmetric(horizontal: 4),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: active ? T.greenTint : null,
              border: Border.all(
                color: active ? T.green : (d.isEmpty ? T.n300 : T.ink),
                width: d.isEmpty && !active ? 1 : 1.5,
              ),
              borderRadius: BorderRadius.circular(2),
            ),
            child: Text(d, style: serif(24, weight: FontWeight.w600)),
          ),
        );
    return Screen(
      masthead: Masthead(
          kicker: reset ? 'OTP · UC-07' : 'ĐĂNG KÝ · BƯỚC 2/5',
          title: 'Xác thực OTP',
          back: true,
          onBack: () => go(context, reset ? 's04' : 's05')),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Nhập mã 6 số vừa gửi tới +84 912 345 678', style: serif(14, color: T.n800, height: 1.5)),
          const SizedBox(height: 24),
          Row(children: [box('4'), box('2'), box('7', active: true), box(''), box(''), box('')]),
          const SizedBox(height: 20),
          Center(child: Text('Gửi lại mã sau 00:42', style: serif(13, color: T.n600, spacing: 0.3))),
          const SizedBox(height: 28),
          PrimaryButton('Xác thực', onTap: () => go(context, 's45', reset ? 'reset' : null)),
          const SizedBox(height: 20),
          const InkRule(bottom: 12, color: T.n300),
          Row(children: [
            Icon(PhosphorIconsDuotone.shieldCheck, size: 18, color: T.green),
            const SizedBox(width: 8),
            Expanded(child: Text('Mã bảo mật hết hạn sau 15 phút. Không chia sẻ với bất kỳ ai.', style: serif(11.5, color: T.n600, height: 1.45))),
          ]),
          if (!reset) ...[
            const SizedBox(height: 24),
            const StepDots(2, 5),
          ],
        ],
      ),
    );
  }
}

// 04 · Quên mật khẩu (UC-07).
class S04 extends StatelessWidget {
  const S04({super.key});
  @override
  Widget build(BuildContext context) {
    return Screen(
      masthead: Masthead(kicker: 'RESET · UC-07', title: 'Quên mật khẩu', back: true, onBack: () => go(context, 's02')),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Nhập số điện thoại đã đăng ký để nhận mã OTP đặt lại mật khẩu.', style: serif(14, color: T.n800, height: 1.5)),
          const SizedBox(height: 24),
          const UnderlineField('Số điện thoại', '912 345 678', focused: true),
          const SizedBox(height: 24),
          PrimaryButton('Gửi mã OTP', onTap: () => go(context, 's03', 'reset')),
          const SizedBox(height: 20),
          Panel(
            bg: T.greenTint,
            border: T.green,
            child: Text('Mã có hiệu lực trong 15 phút. Kiểm tra tin nhắn SMS của bạn.',
                style: serif(13.5, color: T.n800, height: 1.5)),
          ),
          const SizedBox(height: 40),
          SecondaryButton('Quay lại đăng nhập', onTap: () => go(context, 's02')),
        ],
      ),
    );
  }
}

// 05 · Đăng ký · số điện thoại (UC-02, bước 1/5).
class S05 extends StatelessWidget {
  const S05({super.key});
  @override
  Widget build(BuildContext context) {
    return Screen(
      masthead: Masthead(kicker: 'ĐĂNG KÝ · BƯỚC 1/5', title: 'Số điện thoại', back: true, onBack: () => go(context, 's02')),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Số điện thoại là tên đăng nhập của bạn. Chúng tôi gửi mã OTP để xác thực.',
              style: serif(14, color: T.n800, height: 1.5)),
          const SizedBox(height: 24),
          UnderlineField('Số điện thoại', '912 345 678',
              focused: true, prefix: Text('+84', style: serif(16, weight: FontWeight.w600, color: T.n700))),
          const SizedBox(height: 28),
          PrimaryButton('Gửi mã OTP', onTap: () => go(context, 's03')),
          const SizedBox(height: 22),
          const LabeledDivider('hoặc'),
          const SizedBox(height: 20),
          SecondaryButton('Đăng ký với Google', onTap: () => go(context, 's46')),
          const SizedBox(height: 24),
          const StepDots(1, 5),
          const SizedBox(height: 16),
          Center(
            child: GestureDetector(
              onTap: () => go(context, 's02'),
              child: Text('Đã có tài khoản? Đăng nhập', style: serif(13, color: T.n700)),
            ),
          ),
        ],
      ),
    );
  }
}

// 06 · Cấp quyền (Permissions).
class S06 extends StatelessWidget {
  const S06({super.key});
  @override
  Widget build(BuildContext context) {
    Widget row(String n, String title, String rationale, bool on) => ToggleRow(
          leadingNum: Text(n, style: serif(26, weight: FontWeight.w600, color: on ? T.green : T.n400)),
          title: title,
          rationale: rationale,
          value: on,
        );
    return Screen(
      masthead: const Masthead(kicker: 'PERMISSIONS', title: 'Cấp quyền cho DrFamilyOi'),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('DrFamilyOi cần vài quyền để nhắc thuốc đúng giờ, kể cả khi không có mạng.',
              style: serif(14, color: T.n800, height: 1.5)),
          const SizedBox(height: 12),
          row('01', 'Thông báo', 'Báo thức uống thuốc và cảnh báo an toàn.', true),
          row('02', 'Máy ảnh', 'Quét đơn thuốc bằng OCR.', true),
          row('03', 'Đồng bộ nền', 'Cập nhật lịch nhắc trên nhiều thiết bị.', false),
          const SizedBox(height: 24),
          PrimaryButton('Bắt đầu dùng DrFamilyOi', onTap: () => goRoot(context, 's14')),
          const SizedBox(height: 6),
          GhostButton('Để sau', onTap: () => goRoot(context, 's14')),
        ],
      ),
    );
  }
}

// 45 · Mật khẩu — dùng chung cho tạo (UC-02), đặt lại (UC-07), đổi (UC-08).
class S45 extends StatelessWidget {
  const S45({super.key});
  @override
  Widget build(BuildContext context) {
    final mode = routeArg(context); // null = đăng ký, 'reset', 'change'
    final reset = mode == 'reset';
    final change = mode == 'change';
    final kicker = change ? 'BẢO MẬT · UC-08' : (reset ? 'RESET · UC-07' : 'ĐĂNG KÝ · BƯỚC 3/5');
    final title = change ? 'Đổi mật khẩu' : (reset ? 'Đặt lại mật khẩu' : 'Tạo mật khẩu');
    return Screen(
      masthead: Masthead(
          kicker: kicker,
          title: title,
          back: true,
          onBack: () => go(context, change ? 's53' : 's03')),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (change) ...[
            UnderlineField('Mật khẩu hiện tại', '••••••••',
                focused: true, suffix: Icon(PhosphorIconsDuotone.eye, size: 20, color: T.n500)),
            const SizedBox(height: 22),
          ],
          UnderlineField('Mật khẩu mới', '••••••••••',
              focused: !change, suffix: Icon(PhosphorIconsDuotone.eye, size: 20, color: T.n500)),
          const SizedBox(height: 22),
          UnderlineField('Xác nhận mật khẩu mới', '••••••••••',
              suffix: Icon(PhosphorIconsDuotone.checkCircle, size: 20, color: T.green)),
          const SectionLabel('YÊU CẦU'),
          _rule('Tối thiểu 8 ký tự', true),
          _rule('Có chữ hoa và chữ thường', true),
          _rule('Có ít nhất một chữ số', true),
          _rule('Hai ô mật khẩu phải trùng khớp', true),
          const SizedBox(height: 24),
          PrimaryButton(
            change ? 'Đổi mật khẩu' : (reset ? 'Đặt lại & đăng nhập' : 'Tiếp tục'),
            onTap: () => change
                ? go(context, 's53')
                : (reset ? goRoot(context, 's02') : go(context, 's46')),
          ),
          if (!change && !reset) ...[
            const SizedBox(height: 24),
            const StepDots(3, 5),
          ],
        ],
      ),
    );
  }

  Widget _rule(String text, bool ok) => Container(
        padding: const EdgeInsets.symmetric(vertical: 9),
        decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: T.n300, width: 1))),
        child: Row(children: [
          Icon(ok ? PhosphorIconsDuotone.checkCircle : PhosphorIconsDuotone.circle,
              size: 17, color: ok ? T.green : T.n400),
          const SizedBox(width: 9),
          Text(text, style: serif(13, color: ok ? T.n800 : T.n600)),
        ]),
      );
}

// 46 · Thông tin cá nhân (UC-02) — users.full_name, health_profiles.date_of_birth/gender.
class S46 extends StatefulWidget {
  const S46({super.key});
  @override
  State<S46> createState() => _S46State();
}

class _S46State extends State<S46> {
  int gender = 1;
  @override
  Widget build(BuildContext context) {
    return Screen(
      masthead: Masthead(kicker: 'ĐĂNG KÝ · BƯỚC 4/5', title: 'Thông tin cá nhân', back: true, onBack: () => go(context, 's45')),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Tên và ngày sinh giúp dược sĩ tư vấn đúng liều. Bạn có thể sửa lại sau trong Hồ sơ.',
              style: serif(14, color: T.n800, height: 1.5)),
          const SizedBox(height: 24),
          const UnderlineField('Họ và tên', 'Nguyễn Thị Lan', focused: true),
          const SizedBox(height: 22),
          UnderlineField('Ngày sinh', '12/05/1957',
              suffix: Icon(PhosphorIconsDuotone.calendarBlank, size: 20, color: T.n500)),
          const SectionLabel('GIỚI TÍNH'),
          Wrap(spacing: 10, runSpacing: 10, children: [
            for (final (i, g) in ['Nam', 'Nữ', 'Khác'].indexed)
              Chip2(g, selected: gender == i, onTap: () => setState(() => gender = i)),
          ]),
          const SizedBox(height: 28),
          PrimaryButton('Tiếp tục', onTap: () => go(context, 's47')),
          const SizedBox(height: 24),
          const StepDots(4, 5),
        ],
      ),
    );
  }
}

// 47 · Điều khoản & quyền riêng tư (UC-02 bước cuối, UC-03).
class S47 extends StatefulWidget {
  const S47({super.key});
  @override
  State<S47> createState() => _S47State();
}

class _S47State extends State<S47> {
  bool terms = false;
  bool health = false;
  bool marketing = false;
  @override
  Widget build(BuildContext context) {
    Widget check(String title, String sub, bool value, VoidCallback onTap, {bool required = true}) => GestureDetector(
          onTap: onTap,
          behavior: HitTestBehavior.opaque,
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 13),
            decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: T.n300, width: 1))),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Icon(value ? PhosphorIconsDuotone.checkSquare : PhosphorIconsDuotone.square,
                  size: 22, color: value ? T.green : T.n400),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    Flexible(child: Text(title, style: serif(15, weight: FontWeight.w600, height: 1.25))),
                    const SizedBox(width: 8),
                    Tag(required ? 'Bắt buộc' : 'Tuỳ chọn',
                        bg: required ? T.redTint : T.n200, fg: required ? T.red : T.n700),
                  ]),
                  const SizedBox(height: 3),
                  Text(sub, style: serif(12.5, color: T.n700, height: 1.45)),
                ]),
              ),
            ]),
          ),
        );
    final ready = terms && health;
    return Screen(
      masthead: Masthead(kicker: 'ĐĂNG KÝ · BƯỚC 5/5', title: 'Điều khoản sử dụng', back: true, onBack: () => go(context, 's46')),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            height: 190,
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(border: Border.all(color: T.n400, width: 1), borderRadius: BorderRadius.circular(2)),
            child: SingleChildScrollView(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                microLabel('ĐIỀU KHOẢN & CHÍNH SÁCH QUYỀN RIÊNG TƯ · v1.0', color: T.green, size: 9.5),
                const SizedBox(height: 10),
                Text(
                    'DrFamilyOi là công cụ hỗ trợ tuân thủ điều trị, không thay thế chẩn đoán '
                    'hay chỉ định của bác sĩ. Dữ liệu sức khoẻ của bạn (dị ứng, bệnh nền, chỉ số, '
                    'đơn thuốc) được mã hoá khi lưu trữ và chỉ hiển thị cho: chính bạn, người nhà '
                    'bạn cấp quyền, và dược sĩ trong thời gian phiên tư vấn đang diễn ra.\n\n'
                    'Bạn có quyền yêu cầu xuất toàn bộ dữ liệu cá nhân hoặc xoá tài khoản bất kỳ '
                    'lúc nào trong mục Tài khoản & bảo mật. Yêu cầu xoá có thời gian chờ 30 ngày '
                    'trước khi dữ liệu bị xoá vĩnh viễn.\n\n'
                    'Cuộc trò chuyện với trợ lý AI được lưu để cải thiện chất lượng và có thể được '
                    'ẩn danh hoá phục vụ huấn luyện mô hình.',
                    style: serif(13, color: T.n800, height: 1.6)),
              ]),
            ),
          ),
          const SizedBox(height: 8),
          Text('Cuộn để đọc toàn văn.', style: serif(11.5, color: T.n600)),
          const SizedBox(height: 12),
          check('Tôi đồng ý với Điều khoản sử dụng', 'Bao gồm giới hạn trách nhiệm và quy tắc cộng đồng.',
              terms, () => setState(() => terms = !terms)),
          check('Tôi đồng ý cho xử lý dữ liệu sức khoẻ', 'Cần thiết cho cảnh báo tương tác thuốc và tư vấn dược sĩ.',
              health, () => setState(() => health = !health)),
          check('Nhận tin khuyến mãi', 'Có thể tắt bất cứ lúc nào trong Cài đặt.',
              marketing, () => setState(() => marketing = !marketing), required: false),
          const SizedBox(height: 24),
          PrimaryButton('Tạo tài khoản',
              color: ready ? T.green : T.n400,
              onTap: ready ? () => go(context, 's06') : null),
          const SizedBox(height: 24),
          const StepDots(5, 5),
        ],
      ),
    );
  }
}

// 48 · Giới thiệu ứng dụng (UC-01) — guest xem trước khi đăng ký.
class S48 extends StatefulWidget {
  const S48({super.key});
  @override
  State<S48> createState() => _S48State();
}

class _S48State extends State<S48> {
  final _pages = PageController();
  int i = 0;

  static const _slides = [
    (PhosphorIconsDuotone.alarm, '01', 'Không bao giờ quên một liều',
        'Báo thức chạy ngay trên máy, kể cả khi mất mạng. Xác nhận một chạm, người nhà thấy ngay.'),
    (PhosphorIconsDuotone.shieldWarning, '02', 'Cảnh báo trước khi quá muộn',
        'AI đối chiếu đơn mới với dị ứng, bệnh nền và toàn bộ thuốc đang dùng để chặn tương tác nguy hiểm.'),
    (PhosphorIconsDuotone.chatCircleText, '03', 'Dược sĩ thật, trả lời trong vài phút',
        'Nhắn tin hoặc gọi video với dược sĩ đã kiểm định — họ xem được hồ sơ của bạn trong phiên tư vấn.'),
  ];

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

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
              padding: const EdgeInsets.fromLTRB(T.pageH, 12, T.pageH, 12),
              child: Row(children: [
                Expanded(child: microLabel('GIỚI THIỆU · UC-01', color: T.green)),
                GestureDetector(
                  onTap: () => go(context, 's02'),
                  child: Text('Bỏ qua', style: serif(13, color: T.n700, decoration: TextDecoration.underline)),
                ),
              ]),
            ),
            Container(height: 1, color: T.n300),
            Expanded(
              child: PageView(
                controller: _pages,
                onPageChanged: (n) => setState(() => i = n),
                children: [
                  for (final (icon, num, title, body) in _slides)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(T.pageH, 28, T.pageH, 12),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(num, style: serif(64, weight: FontWeight.w600, color: T.greenMid3, height: 1)),
                        const SizedBox(height: 18),
                        Icon(icon, size: 44, color: T.green),
                        const SizedBox(height: 22),
                        Text(title, style: serif(28, weight: FontWeight.w600, height: 1.15, spacing: -0.4)),
                        const SizedBox(height: 14),
                        Container(height: 1, width: 60, color: T.ink),
                        const SizedBox(height: 14),
                        Text(body, style: serif(15, color: T.n800, height: 1.55)),
                      ]),
                    ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(T.pageH, 4, T.pageH, 8),
              child: Column(children: [
                StepDots(i + 1, _slides.length),
                const SizedBox(height: 18),
                PrimaryButton(i == _slides.length - 1 ? 'Bắt đầu' : 'Tiếp',
                    onTap: () => i == _slides.length - 1
                        ? go(context, 's02')
                        : _pages.nextPage(
                            duration: const Duration(milliseconds: 260), curve: Curves.easeOutCubic)),
                GhostButton('Đã có tài khoản? Đăng nhập', onTap: () => go(context, 's02')),
              ]),
            ),
            const GestureIndicator(),
          ],
        ),
      ),
    );
  }
}
