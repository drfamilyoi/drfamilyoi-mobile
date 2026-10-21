// Group A — mockup leftovers: S06 (cấp quyền) and S48 (giới thiệu).
// S01-S05 and S45-S47 are live now and live in features/auth/auth_screens.dart.
import 'package:flutter/material.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';
import '../design.dart';
import '../../mode_switch.dart' show goHome;
import '../../features/auth/onboarding_preferences.dart';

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
          PrimaryButton('Bắt đầu dùng DrFamilyOi', onTap: () => goHome(context)),
          const SizedBox(height: 6),
          GhostButton('Để sau', onTap: () => goHome(context)),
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
  bool _finishing = false;
  bool _showSlides = false;

  @override
  void initState() {
    super.initState();
    _checkIntroduction();
  }

  Future<void> _checkIntroduction() async {
    final completed = await OnboardingPreferences.completed();
    if (!mounted) return;
    if (completed) {
      goRoot(context, 's02');
    } else {
      setState(() => _showSlides = true);
    }
  }


  Future<void> _finish() async {
    if (_finishing) return;
    _finishing = true;
    await OnboardingPreferences.complete();
    if (mounted) goRoot(context, 's02');
  }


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
    if (!_showSlides) return const Scaffold(backgroundColor: T.ground);
    return Scaffold(
      backgroundColor: T.ground,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [

            Container(height: 4, color: T.ink),
            Padding(
              padding: const EdgeInsets.fromLTRB(T.pageH, 12, T.pageH, 12),
              child: Row(children: [
                Expanded(child: microLabel('GIỚI THIỆU · UC-01', color: T.green)),
                GestureDetector(
                  onTap: _finish,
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
                        PhosphorIcon(icon, size: 44, color: T.green),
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
                        ? _finish()
                        : _pages.nextPage(
                            duration: const Duration(milliseconds: 260), curve: Curves.easeOutCubic)),
                GhostButton('Đã có tài khoản? Đăng nhập', onTap: _finish),
              ]),
            ),

          ],
        ),
      ),
    );
  }
}
