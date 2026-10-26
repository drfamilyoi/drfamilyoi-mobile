// Group A — S06 (cấp quyền) and S48 (giới thiệu).
// S01-S05 and S45-S47 are live now and live in features/auth/auth_screens.dart.
import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';
import '../design.dart';
import '../../mode_switch.dart' show goHome;
import '../../features/auth/onboarding_preferences.dart';

// 06 · Cấp quyền (Permissions). Nút chính xin đúng ba quyền được liệt kê.
class S06 extends StatefulWidget {
  const S06({super.key});
  @override
  State<S06> createState() => _S06State();
}

class _S06State extends State<S06> {
  final _on = {Permission.notification: true, Permission.camera: true, Permission.microphone: false};
  bool _asking = false;

  Future<void> _allow() async {
    if (_asking) return;
    setState(() => _asking = true);
    try {
      await [for (final e in _on.entries) if (e.value) e.key].request();
    } catch (_) {
      // Không xin được (máy không hỗ trợ, test): vẫn vào app, bật lại trong Cài đặt.
    }
    if (mounted) await goHome(context);
  }

  @override
  Widget build(BuildContext context) {
    Widget card(Permission p, IconData icon, String title, String tag, Color tagBg, Color tagFg, String body,
            {Widget? extra}) =>
        ShellCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(color: T.ground, borderRadius: BorderRadius.circular(14)),
                child: Icon(icon, size: 24, color: T.green),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(title, style: serif(17, weight: FontWeight.w600, height: 1.3)),
                  const SizedBox(height: 4),
                  Tag(tag, bg: tagBg, fg: tagFg),
                ]),
              ),
              Switch(value: _on[p]!, onChanged: (v) => setState(() => _on[p] = v)),
            ]),
            const SizedBox(height: 10),
            Text(body, style: serif(15, color: T.n700, height: 1.5)),
            if (extra != null) ...[const SizedBox(height: 12), extra],
          ]),
        );
    Widget slot(Color c, String label) => Expanded(
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 8),
            decoration: BoxDecoration(color: T.ground, borderRadius: BorderRadius.circular(10)),
            child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              Container(width: 8, height: 8, decoration: BoxDecoration(color: c, shape: BoxShape.circle)),
              const SizedBox(width: 6),
              Text(label, style: serif(13, weight: FontWeight.w600)),
            ]),
          ),
        );
    return Scaffold(
      backgroundColor: T.ground,
      body: SafeArea(
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(T.pageH, 8, T.pageH, 0),
            child: Row(children: [
              Expanded(child: Text('Cấp quyền thiết bị', style: serif(20, weight: FontWeight.w600))),
              const Tag('Bảo mật'),
            ]),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(T.pageH, 16, T.pageH, 16),
              children: [
                ShellCard(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Container(
                      width: 56,
                      height: 56,
                      decoration: BoxDecoration(color: T.green, borderRadius: BorderRadius.circular(16)),
                      child: const Icon(PhosphorIconsRegular.shieldPlus, size: 28, color: T.shell),
                    ),
                    const SizedBox(height: 12),
                    Text('Để DrFamilyOi chăm sóc bạn chu đáo nhất',
                        style: serif(24, weight: FontWeight.w700, height: 1.25)),
                    const SizedBox(height: 8),
                    Text('Các quyền này giúp nhắc cữ thuốc đúng giờ, quét đơn thuốc và hỏi trợ lý bằng giọng nói. '
                        'Bạn đổi lại được bất cứ lúc nào trong Cài đặt.',
                        style: serif(15, color: T.n700, height: 1.5)),
                  ]),
                ),
                const SizedBox(height: 16),
                card(Permission.notification, PhosphorIconsRegular.bellRinging, 'Thông báo & báo thức nhắc cữ',
                    'Cần thiết', T.redTint, T.red,
                    'Để chuông đúng giờ từng cữ Sáng, Trưa, Chiều, Tối, kể cả khi khoá màn hình hoặc mất mạng.',
                    extra: Row(children: [
                      slot(T.slotMorning, 'Sáng'),
                      const SizedBox(width: 6),
                      slot(T.slotNoon, 'Trưa'),
                      const SizedBox(width: 6),
                      slot(T.slotAfternoon, 'Chiều'),
                      const SizedBox(width: 6),
                      slot(T.slotEvening, 'Tối'),
                    ])),
                const SizedBox(height: 12),
                card(Permission.camera, PhosphorIconsRegular.camera, 'Camera quét đơn thuốc', 'Khuyến nghị',
                    T.greenTint, T.green, 'Chụp đơn thuốc hoặc hộp thuốc để trợ lý tự đọc tên thuốc, liều dùng và tạo lịch uống.'),
                const SizedBox(height: 12),
                card(Permission.microphone, PhosphorIconsRegular.microphone, 'Micro hỏi bằng giọng nói', 'Tuỳ chọn',
                    T.amberTint, T.amber, 'Hỏi trợ lý về cách uống thuốc, tác dụng phụ mà không cần gõ phím.'),
                const SizedBox(height: 16),
                Panel(
                  child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    const Icon(PhosphorIconsRegular.shieldCheck, size: 22, color: T.green),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text('DrFamilyOi chỉ dùng ảnh và giọng nói cho việc quản lý thuốc của bạn.',
                          style: serif(15, height: 1.5)),
                    ),
                  ]),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(T.pageH, 8, T.pageH, 8),
            child: Column(children: [
              PrimaryButton(_asking ? 'Đang xin quyền…' : 'Cho phép & tiếp tục',
                  icon: _asking ? null : PhosphorIconsRegular.arrowRight, onTap: _asking ? null : _allow),
              GhostButton('Để sau', onTap: () => goHome(context)),
            ]),
          ),
        ]),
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
    (
      PhosphorIconsRegular.alarm,
      'Uống đúng cữ, không lo quên liều',
      'Vỉ thuốc theo từng cữ Sáng, Trưa, Chiều, Tối. Báo thức chạy cả khi mất mạng, xác nhận một chạm.',
      [(PhosphorIconsRegular.bellRinging, 'Chuông báo đúng giờ'), (PhosphorIconsRegular.usersThree, 'Người nhà thấy ngay')],
    ),
    (
      PhosphorIconsRegular.shieldWarning,
      'Cảnh báo trước khi quá muộn',
      'Đối chiếu thuốc mới với dị ứng, bệnh nền và các thuốc đang dùng để báo tương tác nguy hiểm.',
      [(PhosphorIconsRegular.shieldCheck, 'Kiểm tra tương tác'), (PhosphorIconsRegular.forkKnife, 'Lưu ý thực phẩm')],
    ),
    (
      PhosphorIconsRegular.chatCircleText,
      'Dược sĩ thật, trả lời trong vài phút',
      'Nhắn tin hoặc gọi với dược sĩ đã được xác minh; họ xem hồ sơ của bạn trong lúc tư vấn.',
      [(PhosphorIconsRegular.videoCamera, 'Gọi thoại & video'), (PhosphorIconsRegular.calendarCheck, 'Đặt lịch hẹn')],
    ),
  ];

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  Widget _blister() {
    Widget tile(Color c, String slot, String time, bool taken, String note) => Expanded(
          child: Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: taken ? T.greenTint : T.shell,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: taken ? Colors.transparent : T.line),
            ),
            child: Column(children: [
              Row(children: [
                Container(width: 8, height: 8, decoration: BoxDecoration(color: c, shape: BoxShape.circle)),
                const SizedBox(width: 4),
                Expanded(child: Text(slot, style: serif(13, weight: FontWeight.w600))),
                Text(time, style: serif(12, color: T.n700)),
              ]),
              const SizedBox(height: 10),
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: taken ? T.greenMid3 : T.shell,
                  shape: BoxShape.circle,
                  border: Border.all(color: taken ? Colors.transparent : T.line),
                ),
                child: Icon(taken ? PhosphorIconsBold.check : PhosphorIconsFill.pill,
                    size: 18, color: taken ? T.green : c),
              ),
              const SizedBox(height: 6),
              Text(note, style: serif(12, color: T.n700)),
            ]),
          ),
        );
    return ShellCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          const Icon(PhosphorIconsRegular.calendarBlank, size: 22, color: T.green),
          const SizedBox(width: 8),
          Expanded(child: Text('Hôm nay', style: serif(16, weight: FontWeight.w600))),
          const Tag('1/4 liều'),
        ]),
        const SizedBox(height: 12),
        Row(children: [
          tile(T.slotMorning, 'Sáng', '07:00', true, 'Đã bóc vỉ'),
          const SizedBox(width: 8),
          tile(T.slotNoon, 'Trưa', '11:30', false, '1 viên'),
        ]),
        const SizedBox(height: 8),
        Row(children: [
          tile(T.slotAfternoon, 'Chiều', '16:30', false, '1 viên'),
          const SizedBox(width: 8),
          tile(T.slotEvening, 'Tối', '20:30', false, '2 viên'),
        ]),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!_showSlides) return const Scaffold(backgroundColor: T.ground);
    final last = i == _slides.length - 1;
    return Scaffold(
      backgroundColor: T.ground,
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(T.pageH, 12, 8, 0),
              child: Row(children: [
                for (var k = 0; k < _slides.length; k++) ...[
                  Expanded(
                    child: Container(
                      height: 4,
                      decoration: BoxDecoration(
                          color: k <= i ? T.green : T.n300, borderRadius: BorderRadius.circular(2)),
                    ),
                  ),
                  const SizedBox(width: 6),
                ],
                const SizedBox(width: 6),
                Text('Bước ${i + 1}/${_slides.length}', style: serif(13, color: T.n700)),
                TextButton(onPressed: _finish, child: const Text('Bỏ qua')),
              ]),
            ),
            Expanded(
              child: PageView(
                controller: _pages,
                onPageChanged: (n) => setState(() => i = n),
                children: [
                  for (final (k, (icon, title, body, chips)) in _slides.indexed)
                    SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(T.pageH, 12, T.pageH, 12),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        if (k == 0)
                          _blister()
                        else
                          ShellCard(
                            padding: const EdgeInsets.symmetric(vertical: 48),
                            child: Center(
                              child: Container(
                                width: 96,
                                height: 96,
                                decoration: const BoxDecoration(color: T.greenTint, shape: BoxShape.circle),
                                child: Icon(icon, size: 44, color: T.green),
                              ),
                            ),
                          ),
                        const SizedBox(height: 24),
                        Text(title, style: serif(28, weight: FontWeight.w700, height: 34 / 28)),
                        const SizedBox(height: 10),
                        Text(body, style: serif(16, color: T.n700, height: 1.5)),
                        const SizedBox(height: 16),
                        Wrap(spacing: 8, runSpacing: 8, children: [
                          for (final (chipIcon, label) in chips)
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                              decoration: BoxDecoration(
                                color: T.shell,
                                borderRadius: BorderRadius.circular(999),
                                border: Border.all(color: T.n200),
                              ),
                              child: Row(mainAxisSize: MainAxisSize.min, children: [
                                Icon(chipIcon, size: 18, color: T.green),
                                const SizedBox(width: 6),
                                Text(label, style: serif(14, weight: FontWeight.w600)),
                              ]),
                            ),
                        ]),
                      ]),
                    ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(T.pageH, 4, T.pageH, 8),
              child: Column(children: [
                PrimaryButton(last ? 'Bắt đầu' : 'Tiếp tục',
                    icon: PhosphorIconsRegular.arrowRight,
                    onTap: () => last
                        ? _finish()
                        : _pages.nextPage(duration: const Duration(milliseconds: 260), curve: Curves.easeOutCubic)),
                const SizedBox(height: 4),
                GhostButton('Đã có tài khoản? Đăng nhập ngay', onTap: _finish),
              ]),
            ),
          ],
        ),
      ),
    );
  }
}
