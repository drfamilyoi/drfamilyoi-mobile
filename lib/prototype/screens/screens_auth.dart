// Group A — Xác thực & Onboarding (screens 01–06).
import 'package:flutter/material.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import '../design.dart';

// 01 · Khởi động (Splash) — whole screen tappable → 02.
class S01 extends StatelessWidget {
  const S01({super.key});
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: T.ground,
      body: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => go(context, 's02'),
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
                Text('AN\nDƯỢC',
                    style: serif(56, weight: FontWeight.w600, height: 0.94, spacing: -1.6)),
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
                    Text('Đang khởi tạo phiên Firebase Auth…', style: serif(12.5, color: T.n700)),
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

// 02 · Đăng nhập (Sign in).
class S02 extends StatefulWidget {
  const S02({super.key});
  @override
  State<S02> createState() => _S02State();
}

class _S02State extends State<S02> {
  int seg = 0;
  @override
  Widget build(BuildContext context) {
    return Screen(
      masthead: const Masthead(kicker: 'AUTHENTICATION · DFOI-01', title: 'Đăng nhập'),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Segmented(const ['Số điện thoại', 'Email'], selected: seg, onTap: (i) => setState(() => seg = i)),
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
          PrimaryButton('Tiếp tục', onTap: () => go(context, 's03')),
          const SizedBox(height: 22),
          const LabeledDivider('hoặc'),
          const SizedBox(height: 20),
          SecondaryButton('Tiếp tục với Google', onTap: () => go(context, 's05')),
          const SizedBox(height: 12),
          SecondaryButton('Tiếp tục với Zalo', onTap: () => go(context, 's05')),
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

// 03 · Xác thực OTP.
class S03 extends StatelessWidget {
  const S03({super.key});
  @override
  Widget build(BuildContext context) {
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
      masthead: Masthead(kicker: 'OTP · DFOI-01', title: 'Xác thực OTP', back: true, onBack: () => go(context, 's02')),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Nhập mã 6 số vừa gửi tới +84 912 345 678', style: serif(14, color: T.n800, height: 1.5)),
          const SizedBox(height: 24),
          Row(children: [box('4'), box('2'), box('7', active: true), box(''), box(''), box('')]),
          const SizedBox(height: 20),
          Center(child: Text('Gửi lại mã sau 00:42', style: serif(13, color: T.n600, spacing: 0.3))),
          const SizedBox(height: 28),
          PrimaryButton('Xác thực', onTap: () => go(context, 's05')),
          const SizedBox(height: 20),
          const InkRule(bottom: 12, color: T.n300),
          Row(children: [
            Icon(PhosphorIconsDuotone.shieldCheck, size: 18, color: T.green),
            const SizedBox(width: 8),
            Expanded(child: Text('Mã bảo mật hết hạn sau 15 phút. Không chia sẻ với bất kỳ ai.', style: serif(11.5, color: T.n600, height: 1.45))),
          ]),
        ],
      ),
    );
  }
}

// 04 · Quên mật khẩu.
class S04 extends StatelessWidget {
  const S04({super.key});
  @override
  Widget build(BuildContext context) {
    return Screen(
      masthead: Masthead(kicker: 'RESET · DFOI-01', title: 'Quên mật khẩu', back: true, onBack: () => go(context, 's02')),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Nhập số điện thoại đã đăng ký để nhận liên kết đặt lại.', style: serif(14, color: T.n800, height: 1.5)),
          const SizedBox(height: 24),
          const UnderlineField('Số điện thoại', '912 345 678', focused: true),
          const SizedBox(height: 24),
          PrimaryButton('Gửi liên kết đặt lại', onTap: () => go(context, 's03')),
          const SizedBox(height: 20),
          Panel(
            bg: T.greenTint,
            border: T.green,
            child: Text('Liên kết có hiệu lực trong 15 phút. Kiểm tra tin nhắn SMS của bạn.',
                style: serif(13.5, color: T.n800, height: 1.5)),
          ),
          const SizedBox(height: 40),
          SecondaryButton('Quay lại đăng nhập', onTap: () => go(context, 's02')),
        ],
      ),
    );
  }
}

// 05 · Chọn vai trò — Dược sĩ removed per requirement.
class S05 extends StatefulWidget {
  const S05({super.key});
  @override
  State<S05> createState() => _S05State();
}

class _S05State extends State<S05> {
  int sel = 0;
  @override
  Widget build(BuildContext context) {
    Widget role(int i, IconData icon, String title, String desc) {
      final selected = sel == i;
      return GestureDetector(
        onTap: () => setState(() => sel = i),
        behavior: HitTestBehavior.opaque,
        child: Container(
          margin: const EdgeInsets.symmetric(horizontal: -T.pageH),
          padding: const EdgeInsets.fromLTRB(T.pageH, 16, T.pageH, 16),
          decoration: BoxDecoration(
            color: selected ? T.greenTint : null,
            border: Border(
              left: BorderSide(color: selected ? T.green : Colors.transparent, width: 4),
              bottom: const BorderSide(color: T.n300, width: 1),
            ),
          ),
          child: Row(
            children: [
              Icon(icon, size: 24, color: selected ? T.green : T.n700),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: serif(16.5, weight: FontWeight.w600)),
                    const SizedBox(height: 3),
                    Text(desc, style: serif(12.5, color: T.n700, height: 1.4)),
                  ],
                ),
              ),
              if (selected) Icon(PhosphorIconsDuotone.checkCircle, size: 22, color: T.green),
            ],
          ),
        ),
      );
    }

    return Screen(
      masthead: const Masthead(kicker: 'ROLE · DFOI-02', title: 'Bạn dùng An Dược\nvới vai trò nào?'),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          role(0, PhosphorIconsDuotone.user, 'Bệnh nhân', 'Theo dõi thuốc, lịch nhắc và hồ sơ sức khỏe của chính bạn.'),
          role(1, PhosphorIconsDuotone.usersThree, 'Người nhà · Caregiver', 'Chăm sóc và theo dõi thuốc cho người thân trong gia đình.'),
          const SizedBox(height: 16),
          Text('Bạn có thể đổi vai trò bất kỳ lúc nào trong phần Cài đặt.', style: serif(12.5, color: T.n600, height: 1.45)),
          const SizedBox(height: 24),
          PrimaryButton('Tiếp tục', onTap: () => go(context, 's06')),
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
      masthead: const Masthead(kicker: 'PERMISSIONS', title: 'Cấp quyền cho An Dược'),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('An Dược cần vài quyền để nhắc thuốc đúng giờ, kể cả khi không có mạng.',
              style: serif(14, color: T.n800, height: 1.5)),
          const SizedBox(height: 12),
          row('01', 'Thông báo', 'Báo thức uống thuốc và cảnh báo an toàn.', true),
          row('02', 'Máy ảnh', 'Quét đơn thuốc bằng OCR.', true),
          row('03', 'Đồng bộ nền', 'Cập nhật lịch nhắc trên nhiều thiết bị.', false),
          const SizedBox(height: 24),
          PrimaryButton('Bắt đầu dùng An Dược', onTap: () => goRoot(context, 's14')),
          const SizedBox(height: 6),
          GhostButton('Để sau', onTap: () => goRoot(context, 's14')),
        ],
      ),
    );
  }
}
