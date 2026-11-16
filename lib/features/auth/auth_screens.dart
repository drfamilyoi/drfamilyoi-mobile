// Group A — live auth screens. These replace the mockup versions of S01–S05 and
// S45–S47; S06 (permissions) and S48 (onboarding) stay in prototype/screens_auth.
//
// Route names are unchanged on purpose: the 55-entry registry and every
// go(context, 'sNN') call elsewhere keeps working untouched.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';
import 'package:pinput/pinput.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show AuthException;

import '../../core/network/page_connection.dart';
import '../../core/widgets/date_wheel.dart';
import '../../core/widgets/terms_reader.dart';
import '../../mode_switch.dart';
import '../../prototype/design.dart';
import '../../widgets/double_back_to_exit.dart';
import 'auth_service.dart';
import 'resend_cooldown.dart';
import 'onboarding_preferences.dart';

// ---------------------------------------------------------------------------
// Shared bits.

/// Ô nhập v2 gõ được: nhãn phía trên, hộp trắng bo 14; đang nhập viền xanh đậm,
/// lỗi viền đỏ kèm câu hướng dẫn bên dưới.
class LiveField extends StatefulWidget {
  final String label;
  final String hint;
  final TextEditingController controller;
  final bool obscure;
  final TextInputType? keyboard;
  final Widget? prefix;
  final String? error;
  final bool autofocus;
  final VoidCallback? onTap;
  final bool readOnly;
  final List<TextInputFormatter>? formatters;
  final Widget? labelTrailing; // "Quên mật khẩu?" cạnh nhãn
  final String? helper;
  const LiveField(
    this.label,
    this.hint, {
    super.key,
    required this.controller,
    this.obscure = false,
    this.keyboard,
    this.prefix,
    this.error,
    this.autofocus = false,
    this.onTap,
    this.readOnly = false,
    this.formatters,
    this.labelTrailing,
    this.helper,
  });

  @override
  State<LiveField> createState() => _LiveFieldState();
}

class _LiveFieldState extends State<LiveField> {
  final _focus = FocusNode();
  late bool _hidden = widget.obscure;

  @override
  void initState() {
    super.initState();
    _focus.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bad = widget.error != null;
    final active = _focus.hasFocus;
    final line = bad ? T.red : (active ? T.ink : T.line);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(children: [
          Expanded(child: Text(widget.label, style: serif(16, weight: FontWeight.w600, color: bad ? T.red : T.ink))),
          ?widget.labelTrailing,
        ]),
        const SizedBox(height: 8),
        Container(
          constraints: const BoxConstraints(minHeight: 56),
          padding: const EdgeInsets.symmetric(horizontal: 16),
          decoration: BoxDecoration(
            color: T.shell,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: line, width: active || bad ? 1.5 : 1),
          ),
          child: Row(
            children: [
              if (widget.prefix != null) ...[widget.prefix!, const SizedBox(width: 12)],
              Expanded(
                child: TextField(
                  controller: widget.controller,
                  focusNode: _focus,
                  obscureText: _hidden,
                  keyboardType: widget.keyboard,
                  autofocus: widget.autofocus,
                  readOnly: widget.readOnly,
                  onTap: widget.onTap,
                  inputFormatters: widget.formatters,
                  style: serif(16, color: T.ink),
                  cursorColor: T.green,
                  decoration: InputDecoration(
                    isDense: true,
                    filled: false,
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                    contentPadding: const EdgeInsets.symmetric(vertical: 16),
                    hintText: widget.hint,
                    hintStyle: serif(16, color: T.n500),
                  ),
                ),
              ),
              if (widget.obscure)
                IconButton(
                  tooltip: _hidden ? 'Hiện mật khẩu' : 'Ẩn mật khẩu',
                  onPressed: () => setState(() => _hidden = !_hidden),
                  icon: Icon(_hidden ? PhosphorIconsRegular.eyeSlash : PhosphorIconsRegular.eye,
                      size: 22, color: T.n700),
                ),
            ],
          ),
        ),
        if (bad) ...[
          const SizedBox(height: 6),
          Text(widget.error!, style: serif(14, color: T.red, height: 1.4)),
        ] else if (widget.helper != null) ...[
          const SizedBox(height: 6),
          Text(widget.helper!, style: serif(14, color: T.n700, height: 1.4)),
        ],
      ],
    );
  }
}

/// Inline failure banner. Sits above the submit button, never a toast — a
/// message that disappears is no use to someone re-reading what they typed.
class ErrorNote extends StatelessWidget {
  final String? message;
  const ErrorNote(this.message, {super.key});
  @override
  Widget build(BuildContext context) {
    if (message == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Panel(
        bg: T.redTint,
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Icon(PhosphorIconsRegular.warningCircle, size: 22, color: T.red),
          const SizedBox(width: 10),
          Expanded(child: Text(message!, style: serif(15, color: T.ink, height: 1.45))),
        ]),
      ),
    );
  }
}

/// Logo DrFamilyOi trong vòng tròn trắng.
class BrandLogo extends StatelessWidget {
  final double size;
  const BrandLogo({super.key, this.size = 32});
  @override
  Widget build(BuildContext context) => Image.asset('assets/images/logo.png',
      width: size, height: size, semanticLabel: 'Logo DrFamilyOi',
      errorBuilder: (_, _, _) => Icon(PhosphorIconsFill.heart, size: size * .7, color: T.green));
}

/// Đầu màn của luồng đăng nhập/đăng ký: nút quay lại + viên thương hiệu ở giữa.
class AuthTopBar extends StatelessWidget {
  final bool back;
  final VoidCallback? onBack;
  final String? title; // có tiêu đề thì thay cho viên thương hiệu
  final Widget? trailing;
  const AuthTopBar({super.key, this.back = true, this.onBack, this.title, this.trailing});
  @override
  Widget build(BuildContext context) => SizedBox(
        height: 56,
        child: Stack(alignment: Alignment.center, children: [
          if (back)
            Align(
              alignment: Alignment.centerLeft,
              child: RoundIconButton(PhosphorIconsRegular.arrowLeft,
                  tooltip: 'Quay lại', onTap: onBack ?? () => Navigator.of(context).maybePop()),
            ),
          if (title != null)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 56),
              child: Text(title!, maxLines: 1, overflow: TextOverflow.ellipsis, style: serif(18, weight: FontWeight.w600)),
            )
          else
          Container(
            padding: const EdgeInsets.fromLTRB(6, 6, 14, 6),
            decoration: BoxDecoration(
              color: T.shell,
              borderRadius: BorderRadius.circular(999),
              border: Border.all(color: T.n200),
            ),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              const BrandLogo(size: 26),
              const SizedBox(width: 8),
              Text('DrFamilyOi', style: serif(15, weight: FontWeight.w700)),
            ]),
          ),
          if (trailing != null) Align(alignment: Alignment.centerRight, child: trailing),
        ]),
      );
}

/// Khung chung của các màn đăng nhập/đăng ký: đầu màn thương hiệu, thân cuộn,
/// không có thanh điều hướng.
class AuthScaffold extends StatelessWidget {
  final Widget body;
  final bool back;
  final VoidCallback? onBack;
  final String? title;
  final Widget? trailing;
  final Widget? bottom; // nút cố định ở đáy
  final Widget? progress; // tiến độ đăng ký, ngay dưới đầu màn
  const AuthScaffold(
      {super.key, required this.body, this.back = true, this.onBack, this.title, this.trailing, this.bottom, this.progress});
  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: T.ground,
        body: SafeArea(
          child: Column(children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(T.pageH, 8, T.pageH, 0),
              child: AuthTopBar(back: back, onBack: onBack, title: title, trailing: trailing),
            ),
            if (progress != null)
              Padding(padding: const EdgeInsets.fromLTRB(T.pageH, 12, T.pageH, 0), child: progress),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(T.pageH, 16, T.pageH, 24),
                child: body,
              ),
            ),
            if (bottom != null)
              Padding(padding: const EdgeInsets.fromLTRB(T.pageH, 8, T.pageH, 16), child: bottom),
          ]),
        ),
      );
}

/// Nhãn nhỏ nền xanh nhạt có icon (vd. "Cổng thành viên an toàn").
class SoftBadge extends StatelessWidget {
  final IconData icon;
  final String text;
  const SoftBadge(this.icon, this.text, {super.key});
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(color: T.greenTint2, borderRadius: BorderRadius.circular(999)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, size: 16, color: T.green),
          const SizedBox(width: 6),
          Flexible(child: Text(text, style: serif(13, weight: FontWeight.w600))),
        ]),
      );
}

/// Dòng chân trang: bảo mật dữ liệu + phiên bản.
Widget authFooter() => Column(children: [
      const SizedBox(height: 24),
      Row(mainAxisAlignment: MainAxisAlignment.center, children: [
        const Icon(PhosphorIconsRegular.shieldCheck, size: 18, color: T.n700),
        const SizedBox(width: 6),
        Flexible(
          child: Text('Dữ liệu sức khoẻ và đơn thuốc được mã hoá.',
              textAlign: TextAlign.center, style: serif(13, color: T.n700)),
        ),
      ]),
    ]);

/// Busy/error plumbing shared by the six live forms.
// W, not T: T is the design system's colour palette and a type parameter
// named T would shadow it inside every method here.
mixin AuthForm<W extends StatefulWidget> on State<W> {
  bool busy = false;
  String? error;

  /// Runs [action], parking the screen in a busy state and turning whatever it
  /// throws into Vietnamese under the button.
  Future<void> run(Future<void> Function() action) async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await action();
    } catch (e) {
      // authErrorText() gộp mọi lỗi lạ về một câu "không kết nối được máy
      // chủ", kể cả khi mạng hoàn toàn bình thường — nhánh cuối của nó là
      // catch-all. Không log bản gốc ở đây thì lúc đi tìm nguyên nhân chỉ còn
      // đúng câu tiếng Việt đó, không biết thật sự hỏng ở đâu.
      debugPrint('auth: ${e.runtimeType} — $e');
      if (mounted) setState(() => error = authErrorText(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  /// UC-06, from S02 and S05 alike. A returning account goes home; a first
  /// Google sign-in joins the email wizard at S46 — Google has proven the email
  /// and stands in for the password, so S05/S03/S45 are the only steps it skips.
  void google() {
    if (!supabaseReady) return go(context, 's46');
    run(() async {
      if (!await signInWithGoogle()) return;
      if (!await hasCompletedSignUp()) {
        draftFromGoogle();
        if (mounted) go(context, 's46');
        return;
      }
      toast('Đăng nhập bằng Google thành công.');
      if (mounted) await goHome(context);
    });
  }

  Widget submitButton(String label, VoidCallback? onTap) => PrimaryButton(
        busy ? 'Đang xử lý…' : label,
        color: busy || onTap == null ? T.n400 : T.green,
        onTap: busy ? null : onTap,
      );
}

// ---------------------------------------------------------------------------
// 01 · Khởi động (Splash) — now a real auth gate.

class S01 extends StatefulWidget {
  const S01({super.key});
  @override
  State<S01> createState() => _S01State();
}

class _S01State extends State<S01> {
  // Held so it can be cancelled: without this the gate fires into a disposed
  // tree if the user taps through first.
  Timer? _gate;
  bool _deciding = false;

  @override
  void initState() {
    super.initState();
    // Long enough to read the wordmark, short enough not to annoy.
    _gate = Timer(const Duration(milliseconds: 900), _decide);
  }

  @override
  void dispose() {
    _gate?.cancel();
    super.dispose();
  }

  Future<void> _decide() async {
    if (!mounted || _deciding || ModalRoute.of(context)?.isCurrent != true) return;
    _deciding = true;
    _gate?.cancel();
    // OTP (and Google) open a session before S46/S47, so a wizard abandoned
    // there comes back as a signed-in user. Without this the next launch lands
    // on S14 and the profile and terms steps are skipped for good. Signing out
    // is enough: S05 or Google picks the same auth user back up.
    if (isSignedIn && !await hasCompletedSignUp()) {
      try {
        await signOut();
      } catch (e) {
        debugPrint('splash: signOut failed ($e)');
      }
    }
    if (!mounted) return;
    // Tài khoản dược sĩ mở lại app là vào thẳng chế độ dược sĩ — goHome() lo.
    if (isSignedIn) {
      await OnboardingPreferences.complete();
      if (mounted && ModalRoute.of(context)?.isCurrent == true) {
        await goHome(context);
      }
    } else {
      final completed = await OnboardingPreferences.completed();
      if (mounted && ModalRoute.of(context)?.isCurrent == true) {
        goRoot(context, completed ? 's02' : 's48');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    Widget dot(Color c, String label) => Row(mainAxisSize: MainAxisSize.min, children: [
          Container(width: 8, height: 8, decoration: BoxDecoration(color: c, shape: BoxShape.circle)),
          const SizedBox(width: 4),
          Text(label, style: serif(13, color: T.n700)),
        ]);
    return Scaffold(
      backgroundColor: T.ground,
      body: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _decide,
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: T.pageH),
            child: Column(
              children: [
                const SizedBox(height: 12),
                Row(children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    decoration: BoxDecoration(
                      color: T.shell,
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(color: T.n200),
                    ),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      Container(
                          width: 8, height: 8, decoration: const BoxDecoration(color: T.green, shape: BoxShape.circle)),
                      const SizedBox(width: 6),
                      Text('Chăm sóc thuốc cho cả nhà', style: serif(13, weight: FontWeight.w600)),
                    ]),
                  ),
                ]),
                const Spacer(flex: 3),
                Container(
                  width: 168,
                  height: 168,
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    color: T.shell,
                    shape: BoxShape.circle,
                    border: Border.all(color: T.n200, width: 6),
                  ),
                  child: const BrandLogo(size: 128),
                ),
                const SizedBox(height: 28),
                Text('DrFamilyOi', style: serif(40, weight: FontWeight.w700, height: 1.1, spacing: -1)),
                const SizedBox(height: 8),
                Text('Chăm sóc từ những điều nhỏ', style: serif(18, color: T.green)),
                const SizedBox(height: 20),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                  decoration: BoxDecoration(
                    color: T.shell,
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(color: T.n200),
                  ),
                  child: Wrap(spacing: 12, children: [
                    dot(T.slotMorning, 'Sáng'),
                    dot(T.slotNoon, 'Trưa'),
                    dot(T.slotAfternoon, 'Chiều'),
                    dot(T.slotEvening, 'Tối'),
                  ]),
                ),
                const Spacer(flex: 4),
                Text(
                    supabaseReady
                        ? 'Đồng hành sức khoẻ cùng gia đình bạn'
                        : 'Chế độ prototype · chưa kết nối Supabase',
                    style: serif(16, color: T.ink)),
                const SizedBox(height: 16),
                SizedBox(
                  width: 192,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(3),
                    child: const LinearProgressIndicator(minHeight: 4, color: T.green, backgroundColor: T.n200),
                  ),
                ),
                const SizedBox(height: 12),
                Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                  const Icon(PhosphorIconsRegular.lockSimple, size: 16, color: T.n700),
                  const SizedBox(width: 6),
                  Text('Chạm để tiếp tục', style: serif(13, color: T.n700)),
                ]),
                const SizedBox(height: 24),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// 02 · Đăng nhập (UC-05 email/mật khẩu, UC-06 Google).

class S02 extends StatefulWidget {
  const S02({super.key});
  @override
  State<S02> createState() => _S02State();
}

class _S02State extends State<S02> with AuthForm {
  final _email = TextEditingController();
  final _password = TextEditingController();
  String? _emailError;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  void _signIn() {
    final bad = validateEmail(_email.text);
    setState(() => _emailError = bad);
    if (bad != null) return;
    if (_password.text.isEmpty) {
      setState(() => error = 'Vui lòng nhập mật khẩu.');
      return;
    }
    if (!supabaseReady) {
      goHome(context);
      return;
    }
    run(() async {
      await signIn(_email.text, _password.text);
      toast('Đăng nhập thành công.');
      if (mounted) await goHome(context);
    });
  }

  @override
  Widget build(BuildContext context) {
    // DFOI-324: mở đè lên chế độ dược sĩ để vào một tài khoản người dùng khác. Back phải về
    // chế độ dược sĩ (phiên vẫn còn), không phải "bấm lần nữa để thoát".
    final switching = routeArg(context) == 'switch';
    final offline = PageConnection.of(context)?.offline == true;
    final screen = AuthScaffold(
      back: switching,
      body: offline ? const ConnectionRetry(
        message: 'Kết nối Internet để đăng nhập.',
      ) : Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Align(alignment: Alignment.centerLeft, child: SoftBadge(PhosphorIconsRegular.lockSimple, 'Cổng thành viên an toàn')),
          const SizedBox(height: 12),
          Text('Đăng nhập', style: serif(32, weight: FontWeight.w700, height: 38 / 32)),
          const SizedBox(height: 8),
          Text('Chào mừng bạn quay lại với DrFamilyOi. Quản lý vỉ thuốc gia đình chu đáo mỗi ngày.',
              style: serif(16, color: T.n700, height: 1.5)),
          const SizedBox(height: 20),
          // UC-06: Google là lối nhanh, giữ vị trí khối "tiện ích nhanh" của mẫu.
          ShellCard(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                Container(
                    width: 8,
                    height: 8,
                    decoration: const BoxDecoration(color: T.slotMorning, shape: BoxShape.circle)),
                const SizedBox(width: 8),
                Expanded(child: Text('Đăng nhập nhanh', style: serif(14, weight: FontWeight.w600, color: T.n700))),
                Flexible(
                  child: Text('Không cần nhớ mật khẩu',
                      textAlign: TextAlign.end, style: serif(13, weight: FontWeight.w600, color: T.green)),
                ),
              ]),
              const SizedBox(height: 12),
              Material(
                color: T.greenTint,
                shape: const StadiumBorder(side: BorderSide(color: T.green)),
                child: InkWell(
                  customBorder: const StadiumBorder(),
                  onTap: busy || offline ? null : google,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(12, 10, 16, 10),
                    child: Row(children: [
                      Container(
                        width: 40,
                        height: 40,
                        alignment: Alignment.center,
                        decoration: const BoxDecoration(color: T.shell, shape: BoxShape.circle),
                        child: const Icon(PhosphorIconsRegular.googleLogo, size: 22, color: T.green),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text('Tiếp tục với Google', style: serif(17, weight: FontWeight.w600)),
                          Text('Dùng tài khoản Google của bạn', style: serif(13, color: T.n700)),
                        ]),
                      ),
                      const Icon(PhosphorIconsRegular.caretRight, size: 20, color: T.green),
                    ]),
                  ),
                ),
              ),
            ]),
          ),
          const SizedBox(height: 20),
          const LabeledDivider('Hoặc đăng nhập bằng email'),
          const SizedBox(height: 20),
          LiveField('Email', 'ban@email.com',
              controller: _email,
              keyboard: TextInputType.emailAddress,
              prefix: const Icon(PhosphorIconsRegular.envelopeSimple, size: 22, color: T.n700),
              error: _emailError),
          const SizedBox(height: 20),
          // ponytail: no "ghi nhớ đăng nhập" toggle — supabase_flutter persists the
          // session either way. Honouring an unchecked box means swapping the auth
          // local storage; add it when someone actually asks for shared devices.
          LiveField('Mật khẩu', '••••••••',
              controller: _password,
              obscure: true,
              prefix: const Icon(PhosphorIconsRegular.lockSimple, size: 22, color: T.n700),
              labelTrailing: GestureDetector(
                onTap: () => go(context, 's04'),
                child: Text('Quên mật khẩu?',
                    style: serif(14, weight: FontWeight.w600, color: T.green, decoration: TextDecoration.underline)),
              )),
          const SizedBox(height: 24),
          ErrorNote(error),
          PrimaryButton(busy ? 'Đang xử lý…' : 'Đăng nhập',
              icon: busy ? null : PhosphorIconsRegular.arrowRight,
              color: busy || offline ? T.n400 : T.green,
              onTap: busy || offline ? null : _signIn),
          const SizedBox(height: 20),
          Center(
            child: GestureDetector(
              onTap: () {
                pharmacistModePending = false;
                go(context, 's05');
              },
              child: RichText(
                text: TextSpan(style: serif(15, color: T.n700), children: [
                  const TextSpan(text: 'Chưa có tài khoản? '),
                  TextSpan(text: 'Đăng ký ngay',
                      style: serif(15, weight: FontWeight.w700, color: T.green, decoration: TextDecoration.underline)),
                ]),
              ),
            ),
          ),
          const SizedBox(height: 12),
          Center(
            child: GestureDetector(
              // Wizard đăng ký dược sĩ (p50 → p41) là màn dược sĩ duy nhất mở
              // được khi chưa đăng nhập. "Đã có tài khoản? Đăng nhập" ở p50
              // quay về đây, không có màn đăng nhập riêng nào cho dược sĩ.
              onTap: () => enterPharmacistMode(context, route: 'p50'),
              child: RichText(
                text: TextSpan(style: serif(15, color: T.n700), children: [
                  const TextSpan(text: 'Bạn là dược sĩ? '),
                  TextSpan(text: 'Đăng ký làm dược sĩ',
                      style: serif(15, weight: FontWeight.w700, color: T.green)),
                ]),
              ),
            ),
          ),
          authFooter(),
        ],
      ),
    );
    return switching ? screen : DoubleBackToExit(child: screen);
  }
}

// ---------------------------------------------------------------------------
// 03 · Xác thực OTP — the 6-digit code emailed by sign-up (UC-02 bước 2/5), by
// "quên mật khẩu" (UC-07), and by "không nhớ mật khẩu hiện tại" on S45 while
// signed in (UC-08). Route arg is '<purpose>:<email>', purpose being 'signup',
// 'recovery' or 'change'; e-mail addresses cannot contain ':' so one split does.

/// Why S03 is open — decides which OtpType the code is and where S03 goes next.
enum OtpPurpose {
  /// UC-02 bước 2/5. The code creates the auth user; S45 then sets a password.
  signup,

  /// UC-07 from S04. A recovery code; S45 'reset' then signs the user in.
  recovery,

  /// UC-08 from S45 'change', signed in but without the current password. The
  /// same recovery code, sent to the account's own email, stands in for it;
  /// S45 'change-otp' then asks only for the new password.
  change,
}

/// Splits S03's `'<purpose>:<email>'` route arg. Email addresses cannot contain
/// ':' so the first one is always the separator; a bare address (old links,
/// the prototype tap-through) or an unknown purpose reads as recovery, which
/// is what it used to be.
({OtpPurpose purpose, String email}) parseOtpArg(String? arg) {
  final a = arg ?? '';
  final i = a.indexOf(':');
  if (i < 0) return (purpose: OtpPurpose.recovery, email: a);
  final purpose = switch (a.substring(0, i)) {
    'signup' => OtpPurpose.signup,
    'change' => OtpPurpose.change,
    _ => OtpPurpose.recovery,
  };
  return (purpose: purpose, email: a.substring(i + 1));
}

class S03 extends StatefulWidget {
  const S03({super.key});
  @override
  State<S03> createState() => _S03State();
}

class _S03State extends State<S03> with AuthForm, ResendCooldown {
  final _otp = TextEditingController();

  // The 60s clock starts on entry — S04/S05/S45 mail a code and then push this
  // screen. See ResendCooldown.
  void _resend(OtpPurpose purpose, String email) {
    run(() async {
      await (purpose == OtpPurpose.signup
          ? sendSignUpOtp(email)
          : sendPasswordReset(email));
      toast('Đã gửi lại mã tới $email.');
      startCooldown();
    });
  }

  @override
  void dispose() {
    _otp.dispose();
    super.dispose();
  }

  void _verify(OtpPurpose purpose, String email) {
    if (_otp.text.length < 6) {
      setState(() => error = 'Nhập đủ 6 chữ số.');
      return;
    }
    // S45's mode for what comes after the code.
    final next = switch (purpose) {
      OtpPurpose.signup => null,
      OtpPurpose.recovery => 'reset',
      OtpPurpose.change => 'change-otp',
    };
    // Mã recovery dùng một lần: S45 thay chỗ S03, để back ở S45 'reset' /
    // 'change-otp' không lùi về một ô mã đã tiêu.
    if (!supabaseReady) {
      return purpose == OtpPurpose.signup
          ? go(context, 's45', next)
          : goReplace(context, 's45', next);
    }
    run(() async {
      if (purpose != OtpPurpose.signup) {
        await verifyRecoveryOtp(email, _otp.text);
        toast('Xác thực thành công. Hãy đặt mật khẩu mới.');
        if (mounted) goReplace(context, 's45', next);
        return;
      }
      await verifySignUpOtp(email, _otp.text);
      // Typing an address that already has an account is a login, not a second
      // account: Supabase hands back the same auth user either way, so send
      // them home instead of walking them through resetting their own password.
      if (await hasCompletedSignUp()) {
        toast('Đăng nhập thành công.');
        if (mounted) await goHome(context);
        return;
      }
      toast('Xác thực email thành công.');
      if (mounted) go(context, 's45');
    });
  }

  @override
  Widget build(BuildContext context) {
    final (:purpose, :email) = parseOtpArg(routeArg(context));
    final signup = purpose == OtpPurpose.signup;
    final theme = PinTheme(
      width: 50,
      height: 58,
      textStyle: serif(26, weight: FontWeight.w700),
      decoration: BoxDecoration(
        color: T.shell,
        border: Border.all(color: T.line),
        borderRadius: BorderRadius.circular(14),
      ),
    );
    return AuthScaffold(
      title: switch (purpose) {
        OtpPurpose.signup => 'Xác thực tài khoản',
        OtpPurpose.recovery => 'Khôi phục tài khoản',
        OtpPurpose.change => 'Đổi mật khẩu',
      },
      // 'change' came from S45 'change', which sits right below.
      onBack: () => switch (purpose) {
            // S05 đẩy S03 lên: lùi về đúng S05 đó (S05 giờ pop về S02 hoặc chế độ dược sĩ,
            // DFOI-324), không đẩy thêm một S05 mới.
            OtpPurpose.signup => Navigator.of(context).canPop() ? Navigator.of(context).pop() : go(context, 's05'),
            OtpPurpose.recovery => go(context, 's04'),
            OtpPurpose.change => back(context),
          },
      progress: signup ? const StepDots(2, 5, label: 'Nhập mã xác thực') : null,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Nhập mã xác thực', style: serif(32, weight: FontWeight.w700, height: 38 / 32)),
          const SizedBox(height: 8),
          RichText(
            text: TextSpan(style: serif(16, color: T.n700, height: 1.5), children: [
              const TextSpan(text: 'Mã 6 chữ số vừa được gửi tới '),
              TextSpan(text: email, style: serif(16, weight: FontWeight.w700, height: 1.5)),
              const TextSpan(text: '.'),
            ]),
          ),
          if (purpose != OtpPurpose.change) ...[
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerLeft,
              child: GestureDetector(
                onTap: () => go(context, signup ? 's05' : 's04'),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Text('Đổi email',
                      style: serif(15, weight: FontWeight.w600, decoration: TextDecoration.underline)),
                  const SizedBox(width: 6),
                  const Icon(PhosphorIconsRegular.pencilSimple, size: 16, color: T.green),
                ]),
              ),
            ),
          ],
          const SizedBox(height: 24),
          Pinput(
            length: 6,
            controller: _otp,
            keyboardType: TextInputType.number,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            defaultPinTheme: theme,
            focusedPinTheme: theme.copyWith(
              decoration: BoxDecoration(
                color: T.shell,
                border: Border.all(color: T.green, width: 2),
                borderRadius: BorderRadius.circular(14),
              ),
            ),
            submittedPinTheme: theme,
            onCompleted: (_) => _verify(purpose, email),
          ),
          const SizedBox(height: 20),
          Center(
            child: Material(
              color: T.shell,
              shape: const StadiumBorder(side: BorderSide(color: T.n200)),
              child: InkWell(
                customBorder: const StadiumBorder(),
                onTap: busy || !canResend ? null : () => _resend(purpose, email),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    Icon(canResend ? PhosphorIconsRegular.arrowClockwise : PhosphorIconsRegular.clock,
                        size: 18, color: T.green),
                    const SizedBox(width: 8),
                    Text(canResend ? 'Gửi lại mã' : 'Gửi lại mã sau $cooldown giây',
                        style: serif(15, weight: FontWeight.w600)),
                  ]),
                ),
              ),
            ),
          ),
          const SizedBox(height: 28),
          ErrorNote(error),
          PrimaryButton(busy ? 'Đang xử lý…' : 'Xác nhận mã',
              icon: busy ? null : PhosphorIconsRegular.arrowRight,
              color: busy ? T.n400 : T.green,
              onTap: busy ? null : () => _verify(purpose, email)),
          const SizedBox(height: 20),
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Icon(PhosphorIconsRegular.shieldCheck, size: 20, color: T.n700),
            const SizedBox(width: 8),
            Expanded(
                child: Text('Mã hết hạn sau 60 phút. Không chia sẻ mã với bất kỳ ai.',
                    style: serif(14, color: T.n700, height: 1.45))),
          ]),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// 04 · Quên mật khẩu (UC-07).

class S04 extends StatefulWidget {
  const S04({super.key});
  @override
  State<S04> createState() => _S04State();
}

class _S04State extends State<S04> with AuthForm {
  final _email = TextEditingController();
  final _phone = TextEditingController();
  bool _byPhone = false;
  String? _emailError;

  @override
  void dispose() {
    _email.dispose();
    _phone.dispose();
    super.dispose();
  }

  void _send() {
    if (_byPhone) {
      final err = validatePhone(_phone.text);
      if (err != null) return setState(() => error = err);
      final e164 = normalizePhone(_phone.text);
      if (!supabaseReady) return go(context, 's60', 'recovery:$e164');
      run(() async {
        await sendPhoneRecoveryOtp(e164); // AC7; 'chưa được đăng ký' khi không thuộc ai
        if (mounted) go(context, 's60', 'recovery:$e164');
      });
      return;
    }
    final bad = validateEmail(_email.text);
    setState(() => _emailError = bad);
    if (bad != null) return;
    final email = _email.text.trim();
    if (!supabaseReady) return go(context, 's03', 'recovery:$email');
    run(() async {
      // resetPasswordForEmail() im lặng với địa chỉ chưa có tài khoản, nên
      // không hỏi trước là đẩy người dùng sang S03 ngồi chờ một mã không tới.
      if (!await emailTaken(email)) {
        if (mounted) {
          setState(() => _emailError = 'Email này chưa đăng ký tài khoản.');
        }
        return;
      }
      await sendPasswordReset(email);
      toast('Đã gửi mã đặt lại mật khẩu tới $email.');
      if (mounted) go(context, 's03', 'recovery:$email');
    });
  }

  @override
  Widget build(BuildContext context) {
    return AuthScaffold(
      title: 'Khôi phục tài khoản',
      onBack: () => go(context, 's02'),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Align(
              alignment: Alignment.centerLeft,
              child: SoftBadge(PhosphorIconsRegular.shieldCheck, 'Xác thực an toàn')),
          const SizedBox(height: 12),
          Text('Quên mật khẩu?', style: serif(32, weight: FontWeight.w700, height: 38 / 32)),
          const SizedBox(height: 8),
          Text(
              _byPhone
                  ? 'Đừng lo, nhập số điện thoại đã đăng ký để nhận mã đặt lại mật khẩu và truy cập lại tủ thuốc gia đình.'
                  : 'Đừng lo, nhập email đã đăng ký để nhận mã đặt lại mật khẩu và truy cập lại tủ thuốc gia đình.',
              style: serif(16, color: T.n700, height: 1.5)),
          const SizedBox(height: 24),
          if (_byPhone)
            LiveField('Số điện thoại đã đăng ký', '0912 345 678',
                controller: _phone,
                keyboard: TextInputType.phone,
                prefix: const Icon(PhosphorIconsRegular.phone, size: 22, color: T.n700))
          else
            LiveField('Email đã đăng ký', 'ban@email.com',
                controller: _email,
                keyboard: TextInputType.emailAddress,
                prefix: const Icon(PhosphorIconsRegular.envelopeSimple, size: 22, color: T.n700),
                error: _emailError),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(
              onPressed: () => setState(() {
                _byPhone = !_byPhone;
                error = null;
                _emailError = null;
              }),
              child: Text(_byPhone ? 'Dùng email' : 'Dùng số điện thoại',
                  style: serif(15, weight: FontWeight.w600, decoration: TextDecoration.underline)),
            ),
          ),
          const SizedBox(height: 12),
          Panel(
            bg: T.amberTint,
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Icon(PhosphorIconsRegular.shieldWarning, size: 22, color: T.amber),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                    _byPhone
                        ? 'Mã gồm 6 chữ số và có hiệu lực trong 5 phút. Kiểm tra tin nhắn SMS của bạn.'
                        : 'Mã gồm 6 chữ số và có hiệu lực trong 60 phút. Kiểm tra hộp thư của bạn.',
                    style: serif(15, color: T.amber, height: 1.5)),
              ),
            ]),
          ),
          const SizedBox(height: 24),
          ErrorNote(error),
          PrimaryButton(busy ? 'Đang xử lý…' : 'Gửi mã khôi phục',
              icon: busy ? null : PhosphorIconsRegular.arrowRight,
              color: busy ? T.n400 : T.green,
              onTap: busy ? null : _send),
          const SizedBox(height: 12),
          SecondaryButton('Quay lại đăng nhập', onTap: () => go(context, 's02')),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// 05 · Đăng ký · email (UC-02, bước 1/5).
// The OTP sits *before* the password: nothing is stored until the address is
// proven, and an unverified address can never own an account.

class S05 extends StatefulWidget {
  const S05({super.key});
  @override
  State<S05> createState() => _S05State();
}

class _S05State extends State<S05> with AuthForm {
  final _email = TextEditingController(text: signUpDraft.email);
  String? _emailError;

  @override
  void dispose() {
    _email.dispose();
    super.dispose();
  }

  void _next() {
    final bad = validateEmail(_email.text);
    setState(() => _emailError = bad);
    if (bad != null) return;
    final email = _email.text.trim();
    signUpDraft.email = email;
    if (!supabaseReady) return go(context, 's03', 'signup:$email');
    run(() async {
      // signInWithOtp() không bao giờ báo "already registered" — nó nhận cả
      // email đã có tài khoản và lặng lẽ đăng nhập người đó ở S03. Hỏi trước
      // (migrations/011) thì mới nói được câu đúng.
      if (await emailTaken(email)) {
        if (mounted) {
          setState(() => _emailError = 'Email này đã tồn tại. Hãy đăng nhập.');
        }
        return;
      }
      await sendSignUpOtp(email);
      toast('Đã gửi mã xác thực tới $email.');
      if (mounted) go(context, 's03', 'signup:$email');
    });
  }

  @override
  Widget build(BuildContext context) {
    return AuthScaffold(
      // Mở từ S02 (hoặc đè lên chế độ dược sĩ, DFOI-324) thì lùi về đúng chỗ đó.
      onBack: () => Navigator.of(context).canPop() ? Navigator.of(context).pop() : go(context, 's02'),
      progress: const StepDots(1, 5, label: 'Thông tin đăng ký'),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Tạo tài khoản mới', style: serif(32, weight: FontWeight.w700, height: 38 / 32)),
          const SizedBox(height: 8),
          Text('Bắt đầu quản lý vỉ thuốc và chăm sóc sức khoẻ cho bạn cùng người thân ngay hôm nay.',
              style: serif(16, color: T.n700, height: 1.5)),
          const SizedBox(height: 24),
          LiveField('Email của bạn', 'ban@email.com',
              controller: _email,
              keyboard: TextInputType.emailAddress,
              prefix: const Icon(PhosphorIconsRegular.envelopeSimple, size: 22, color: T.n700),
              helper: 'Email là tên đăng nhập. Mã 6 số sẽ được gửi tới đây để xác thực.',
              error: _emailError),
          const SizedBox(height: 28),
          ErrorNote(error),
          PrimaryButton(busy ? 'Đang xử lý…' : 'Nhận mã xác thực',
              icon: busy ? null : PhosphorIconsRegular.arrowRight,
              color: busy ? T.n400 : T.green,
              onTap: busy ? null : _next),
          const SizedBox(height: 20),
          const LabeledDivider('hoặc'),
          const SizedBox(height: 20),
          SecondaryButton('Đăng ký với Google', icon: PhosphorIconsRegular.googleLogo, onTap: busy ? null : google),
          const SizedBox(height: 24),
          Center(
            child: GestureDetector(
              onTap: () => go(context, 's02'),
              child: RichText(
                text: TextSpan(style: serif(15, color: T.n700), children: [
                  const TextSpan(text: 'Đã có tài khoản? '),
                  TextSpan(text: 'Đăng nhập',
                      style: serif(15, weight: FontWeight.w700, color: T.green, decoration: TextDecoration.underline)),
                ]),
              ),
            ),
          ),
          authFooter(),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// 45 · Mật khẩu — tạo (UC-02 bước 3/5), đặt lại (UC-07), đổi (UC-08).

class S45 extends StatefulWidget {
  const S45({super.key});
  @override
  State<S45> createState() => _S45State();
}

class _S45State extends State<S45> with AuthForm {
  final _current = TextEditingController();
  final _next = TextEditingController();
  final _confirm = TextEditingController();

  @override
  void initState() {
    super.initState();
    // Live checkmarks as the rules are met. _current too: _ready() reads it, and
    // typing it last must still enable the button.
    _current.addListener(() => setState(() {}));
    _next.addListener(() => setState(() {}));
    _confirm.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _current.dispose();
    _next.dispose();
    _confirm.dispose();
    super.dispose();
  }

  bool get _matches => _next.text.isNotEmpty && _next.text == _confirm.text;

  bool _ready(String? mode) =>
      validatePassword(_next.text) == null &&
      _matches &&
      (mode != 'change' || _current.text.isNotEmpty);

  void _submit(String? mode) {
    final bad = validatePassword(_next.text);
    if (bad != null) return setState(() => error = bad);
    if (!_matches) return setState(() => error = 'Hai ô mật khẩu chưa trùng khớp.');

    switch (mode) {
      case 'change':
        if (!supabaseReady) return _backToSettings();
        run(() async {
          await changePassword(_current.text, _next.text);
          toast('Đổi mật khẩu thành công.');
          if (mounted) _backToSettings();
        });
      case 'change-otp':
        // S03 vừa xác thực mã gửi tới email của chính tài khoản này — mã đứng
        // thay mật khẩu hiện tại, nên chỉ còn đặt mật khẩu mới. Phiên vẫn giữ.
        if (!supabaseReady) return _backToSettings();
        run(() async {
          await updatePassword(_next.text);
          toast('Đổi mật khẩu thành công.');
          if (mounted) _backToSettings();
        });
      case 'reset':
        // S03 đã mở phiên recovery — một lần đăng nhập thật. Đặt mật khẩu
        // xong thì vào app luôn như nút hứa ("Đặt lại & đăng nhập"), qua
        // goHome() như mọi lối ra khỏi cửa đăng nhập: dược sĩ vào thẳng chế độ
        // dược sĩ, còn lại S14. Trước đây đăng xuất rồi đá về S02, bắt gõ lại
        // đúng mật khẩu vừa đặt.
        if (!supabaseReady) {
          goHome(context);
          return;
        }
        run(() async {
          await resetPassword(_next.text);
          toast('Đặt lại mật khẩu thành công.');
          if (mounted) await goHome(context);
        });
      default:
        signUpDraft.password = _next.text;
        go(context, 's46');
    }
  }

  /// UC-08 khi không nhớ mật khẩu hiện tại (hoặc chưa từng có — tài khoản chỉ
  /// đăng nhập Google): mã recovery gửi tới email của chính tài khoản đứng thay
  /// mật khẩu cũ, rồi S03 → S45 'change-otp'. Email lấy từ phiên, không cho
  /// gõ, để mã chỉ đi tới hộp thư của người đang đăng nhập.
  ///
  /// Không dùng reauthenticate(): nó gửi template "Reauthentication", chưa
  /// dựng như ba template trong docs/, nên người dùng nhận link thay vì mã 6 số.
  void _verifyByEmail() {
    final email = currentUser?.email;
    if (!supabaseReady) return go(context, 's03', 'change:${email ?? ''}');
    if (email == null || email.isEmpty) {
      return setState(() => error = 'Tài khoản chưa có email để nhận mã.');
    }
    run(() async {
      try {
        await sendPasswordReset(email);
        toast('Đã gửi mã xác minh tới $email.');
      } on AuthException catch (e) {
        // Bấm lại trong vòng 60s (vd. lùi từ S03 rồi bấm lần nữa): Supabase
        // không gửi mã mới, nhưng mã vừa gửi vẫn dùng được — vào S03 nhập mã
        // đó, đếm ngược nốt số giây còn lại thay vì báo lỗi.
        final wait = resendWaitSeconds(e.message);
        if (wait == null) rethrow;
        ResendCooldown.startNextAt(wait);
        toast('Mã gửi lúc nãy tới $email vẫn dùng được.');
      }
      if (mounted) go(context, 's03', 'change:$email');
    });
  }

  /// Về S53 đang nằm bên dưới (S53 → S45 → S45 'change-otp', S03 đã bị thay
  /// chỗ), không đẩy thêm
  /// một S53 nữa lên trên: back ở S53 không được dẫn ngược vào màn nhập mã đã
  /// dùng. Không tìm thấy S53 (mở S45 từ chỗ khác) thì mở mới.
  void _backToSettings() {
    final nav = Navigator.of(context);
    var found = false;
    nav.popUntil((r) => (found = r.settings.name == 's53') || r.isFirst);
    if (!found) nav.pushNamed('s53');
  }

  @override
  Widget build(BuildContext context) {
    final mode = routeArg(context);
    final reset = mode == 'reset';
    // 'change-otp': cùng màn đổi mật khẩu, nhưng mã email đã thay mật khẩu cũ.
    final askCurrent = mode == 'change';
    final change = askCurrent || mode == 'change-otp';
    final signup = !change && !reset;
    final p = _next.text;
    final ready = _ready(mode) && !busy;
    return AuthScaffold(
      title: change ? 'Đổi mật khẩu' : (reset ? 'Đặt lại mật khẩu' : 'Thiết lập mật khẩu'),
      onBack: () => change ? _backToSettings() : go(context, reset ? 's04' : 's05'),
      progress: signup ? const StepDots(3, 5, label: 'Mật khẩu bảo vệ') : null,
      bottom: Column(mainAxisSize: MainAxisSize.min, children: [
        ErrorNote(error),
        PrimaryButton(
          busy
              ? 'Đang xử lý…'
              : (change ? 'Đổi mật khẩu' : (reset ? 'Đặt lại & đăng nhập' : 'Tiếp tục (Bước 4/5)')),
          icon: busy ? null : PhosphorIconsRegular.arrowRight,
          color: ready ? T.green : T.n400,
          onTap: ready ? () => _submit(mode) : null,
        ),
      ]),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(change ? 'Đổi mật khẩu' : 'Tạo mật khẩu an toàn', style: serif(20, weight: FontWeight.w600)),
          const SizedBox(height: 6),
          Text('Mật khẩu bảo vệ tủ thuốc và thông tin y tế của gia đình bạn trên DrFamilyOi.',
              style: serif(16, color: T.n700, height: 1.5)),
          const SizedBox(height: 16),
          ShellCard(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              if (askCurrent) ...[
                LiveField('Mật khẩu hiện tại', '••••••••', controller: _current, obscure: true),
                const SizedBox(height: 8),
                GestureDetector(
                  onTap: busy ? null : _verifyByEmail,
                  child: Text('Không nhớ mật khẩu hiện tại? Xác minh bằng mã qua email',
                      style: serif(14, weight: FontWeight.w600, height: 1.45, decoration: TextDecoration.underline)),
                ),
                const SizedBox(height: 20),
              ],
              LiveField('Mật khẩu mới', '••••••••••',
                  controller: _next,
                  obscure: true,
                  labelTrailing: Text('Bắt buộc', style: serif(13, color: T.n700))),
              const SizedBox(height: 20),
              LiveField('Xác nhận lại mật khẩu', '••••••••••',
                  controller: _confirm,
                  obscure: true,
                  labelTrailing: _matches
                      ? Row(mainAxisSize: MainAxisSize.min, children: [
                          const Icon(PhosphorIconsRegular.checkCircle, size: 16, color: T.green),
                          const SizedBox(width: 4),
                          Text('Khớp', style: serif(13, weight: FontWeight.w600)),
                        ])
                      : null),
              const SizedBox(height: 16),
              const Divider(),
              const SizedBox(height: 12),
              Text('Tiêu chuẩn an toàn', style: serif(15, weight: FontWeight.w600)),
              const SizedBox(height: 10),
              _rule('Tối thiểu 8 ký tự', hasMinLength(p)),
              _rule('Có chữ hoa và chữ thường', hasBothCases(p)),
              _rule('Có ít nhất một chữ số', hasDigit(p)),
              _rule('Hai ô mật khẩu trùng khớp', _matches),
            ]),
          ),
          authFooter(),
        ],
      ),
    );
  }

  Widget _rule(String text, bool ok) => Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: ok ? T.greenTint : T.shell,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: ok ? T.greenMid3 : T.line),
        ),
        child: Row(children: [
          Icon(ok ? PhosphorIconsFill.checkCircle : PhosphorIconsRegular.circle,
              size: 22, color: ok ? T.green : T.n500),
          const SizedBox(width: 10),
          Expanded(child: Text(text, style: serif(15, color: ok ? T.ink : T.n700))),
        ]),
      );
}

// ---------------------------------------------------------------------------
// 46 · Thông tin cá nhân (UC-02 bước 3/4) — users.full_name + health_profiles.

class S46 extends StatefulWidget {
  const S46({super.key});
  @override
  State<S46> createState() => _S46State();
}

class _S46State extends State<S46> with AuthForm {
  final _name = TextEditingController(text: signUpDraft.fullName);
  final _phone = TextEditingController(
      text: signUpDraft.phone.isEmpty ? '' : signUpDraft.phone);
  // fix #3: dược sĩ chuyển sang chế độ người dùng lần đầu (không phải đăng ký mới).
  final _mode = userModeOnboarding;
  final _dob = TextEditingController();
  DateTime? _birthday;
  int _gender = 1;
  String? _nameError;
  String? _phoneError;

  static const _genders = ['Nam', 'Nữ', 'Khác'];
  static const _genderCodes = ['MALE', 'FEMALE', 'OTHER'];

  @override
  void initState() {
    super.initState();
    _name.addListener(() => setState(() {})); // chữ cái trên ảnh đại diện theo tên đang gõ
  }

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    _dob.dispose();
    super.dispose();
  }

  Future<void> _pickBirthday() async {
    final now = DateTime.now();
    // ponytail: showDatePicker is the platform's own — already localised, already
    // accessible, already handles leap years. No calendar package.
    final picked = await pickDateWheel(context,
        title: 'Chọn ngày sinh',
        initial: _birthday ?? DateTime(now.year - 30),
        first: DateTime(now.year - 120),
        last: now);
    if (picked == null) return;
    setState(() {
      _birthday = picked;
      _dob.text = '${picked.day.toString().padLeft(2, '0')}/'
          '${picked.month.toString().padLeft(2, '0')}/${picked.year}';
    });
  }

  void _next() {
    if (_name.text.trim().isEmpty) {
      return setState(() => _nameError = 'Vui lòng nhập họ và tên.');
    }
    setState(() => _nameError = null);
    signUpDraft
      ..fullName = _name.text.trim()
      ..gender = _genderCodes[_gender]
      ..dateOfBirth = _birthday == null
          ? null
          : '${_birthday!.year}-${_birthday!.month.toString().padLeft(2, '0')}-'
              '${_birthday!.day.toString().padLeft(2, '0')}';
    final perr = validatePhone(_phone.text);
    if (perr != null) return setState(() => _phoneError = perr);
    setState(() => _phoneError = null);
    final e164 = normalizePhone(_phone.text);
    if (signUpDraft.phone == e164) return go(context, 's47'); // đã xác minh số này trong lần trước
    if (!supabaseReady) {
      signUpDraft.phone = e164;
      return go(context, 's47');
    }
    run(() async {
      await sendPhoneChangeOtp(e164); // AC1/AC2
      if (mounted) go(context, 's60', 'register:$e164');
    });
  }

  @override
  Widget build(BuildContext context) {
    final initial = _name.text.trim().isEmpty
        ? '?'
        : _name.text.trim().split(RegExp(r'\s+')).last.characters.first.toUpperCase();
    final age = _birthday == null ? null : (DateTime.now().difference(_birthday!).inDays / 365.25).floor();
    const icons = [PhosphorIconsRegular.genderMale, PhosphorIconsRegular.genderFemale, null];
    return AuthScaffold(
      title: 'Thông tin cá nhân',
      // Pharmacist switching to user mode: back cancels and returns to pharmacist mode underneath.
      // No password in the draft means the Google path, which never saw S45.
      onBack: _mode
          ? () {
              userModeOnboarding = false;
              Navigator.of(context).pop();
            }
          : () => go(context, signUpDraft.password.isEmpty ? 's02' : 's45'),
      progress: _mode
          ? const StepDots(1, 2, label: 'Hồ sơ đại diện')
          : const StepDots(4, 5, label: 'Hồ sơ đại diện'),
      bottom: Column(mainAxisSize: MainAxisSize.min, children: [
        ErrorNote(error),
        PrimaryButton('Tiếp tục (Bước cuối)', icon: PhosphorIconsRegular.arrowRight, onTap: busy ? null : _next),
      ]),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Bạn tên là gì?', style: serif(32, weight: FontWeight.w700, height: 38 / 32)),
          const SizedBox(height: 8),
          Text('Tên giúp DrFamilyOi xưng hô khi nhắc buổi thuốc; ngày sinh giúp dược sĩ tư vấn đúng liều. '
              'Bạn có thể sửa lại sau trong Hồ sơ.',
              style: serif(16, color: T.n700, height: 1.5)),
          const SizedBox(height: 16),
          ShellCard(
            child: Row(children: [
              Container(
                width: 72,
                height: 72,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: T.shell,
                  shape: BoxShape.circle,
                  border: Border.all(color: T.green, width: 2),
                ),
                child: Text(initial, style: serif(28, weight: FontWeight.w700)),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('Ảnh đại diện', style: serif(16, weight: FontWeight.w600)),
                  Text('Giúp người thân nhận ra bạn ngay. Thêm ảnh sau trong Hồ sơ.',
                      style: serif(14, color: T.n700, height: 1.4)),
                ]),
              ),
            ]),
          ),
          const SizedBox(height: 16),
          ShellCard(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              LiveField('Họ và tên *', 'Nguyễn Thị Lan', controller: _name, error: _nameError),
              const SizedBox(height: 20),
              LiveField('Số điện thoại *', '0912 345 678',
                  controller: _phone,
                  keyboard: TextInputType.phone,
                  prefix: const Icon(PhosphorIconsRegular.phone, size: 22, color: T.n700),
                  error: _phoneError),
              const SizedBox(height: 20),
              LiveField('Ngày tháng năm sinh', 'dd/mm/yyyy',
                  controller: _dob,
                  readOnly: true,
                  onTap: _pickBirthday,
                  prefix: const Icon(PhosphorIconsRegular.calendarBlank, size: 22, color: T.n700),
                  labelTrailing: age == null ? null : Text('$age tuổi', style: serif(13, weight: FontWeight.w600)),
                  helper: 'Dùng để đối chiếu liều an toàn theo tuổi.'),
              const SizedBox(height: 20),
              Text('Giới tính sinh học', style: serif(16, weight: FontWeight.w600)),
              const SizedBox(height: 10),
              Row(children: [
                for (final (i, g) in _genders.indexed) ...[
                  if (i > 0) const SizedBox(width: 8),
                  Expanded(
                    child: Semantics(
                      button: true,
                      selected: _gender == i,
                      child: Material(
                        color: _gender == i ? T.green : T.n200,
                        shape: const StadiumBorder(),
                        child: InkWell(
                          customBorder: const StadiumBorder(),
                          onTap: () => setState(() => _gender = i),
                          child: SizedBox(
                            height: 48,
                            child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                              if (icons[i] != null) ...[
                                Icon(icons[i], size: 18, color: _gender == i ? T.shell : T.ink),
                                const SizedBox(width: 6),
                              ],
                              Text(g,
                                  style: serif(16,
                                      weight: FontWeight.w600, color: _gender == i ? T.shell : T.ink)),
                            ]),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ]),
            ]),
          ),
          const SizedBox(height: 16),
          Panel(
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Icon(PhosphorIconsRegular.shieldCheck, size: 22, color: T.green),
              const SizedBox(width: 10),
              Expanded(
                child: Text('Dữ liệu sức khoẻ được mã hoá. Bạn xem và sửa được bất cứ lúc nào trong Hồ sơ sức khoẻ.',
                    style: serif(15, height: 1.5)),
              ),
            ]),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// 47 · Điều khoản (UC-02 bước 5/5, UC-03) — the account is finished here.

/// Điều khoản người dùng (S47), từng mục — đọc trong [showTermsReader], đồng ý một lần ở cuối (Huy 13/11).
const userTermsVersion = 'v1.1';
const userTermsSections = <TermsSection>[
  ('Phạm vi dịch vụ',
      'DrFamilyOi là công cụ hỗ trợ tuân thủ điều trị, không thay thế chẩn đoán hay chỉ định của bác sĩ. Ứng dụng '
      'không đưa ra chẩn đoán y khoa và không thay thế việc thăm khám trực tiếp trong trường hợp khẩn cấp.'),
  ('Dữ liệu sức khoẻ',
      'Bạn đồng ý cho DrFamilyOi xử lý dữ liệu sức khoẻ (dị ứng, bệnh nền, chỉ số, đơn thuốc) để cảnh báo tương tác '
      'thuốc và phục vụ tư vấn dược sĩ. Dữ liệu được mã hoá khi lưu trữ và chỉ hiển thị cho: chính bạn, người nhà bạn '
      'cấp quyền, và dược sĩ trong thời gian phiên tư vấn đang diễn ra. Khi phiên kết thúc, quyền xem của dược sĩ tự '
      'động chấm dứt.'),
  ('Quyền với dữ liệu cá nhân',
      'Bạn có quyền yêu cầu xoá tài khoản bất kỳ lúc nào trong mục Tài khoản & bảo mật. Yêu cầu xoá có thời gian chờ '
      '30 ngày trước khi dữ liệu bị xoá vĩnh viễn; trong thời gian đó bạn có thể huỷ yêu cầu bằng cách đăng nhập lại.'),
  ('Gói dịch vụ và thanh toán',
      'Giá gói và phí tư vấn được hiển thị trước khi bạn xác nhận thanh toán và do máy chủ quyết định, không do ứng '
      'dụng trên máy bạn tính. Giao dịch thực hiện qua cổng thanh toán của bên thứ ba theo điều khoản riêng của họ.'),
  ('Trợ lý AI',
      'Cuộc trò chuyện với trợ lý AI được lưu để cải thiện chất lượng và có thể được ẩn danh hoá phục vụ huấn luyện mô '
      'hình. Trợ lý AI có thể trả lời sai; mọi quyết định dùng thuốc cần được dược sĩ hoặc bác sĩ xác nhận.'),
  ('Bảo mật tài khoản',
      'Bạn chịu trách nhiệm giữ bí mật mật khẩu và mã OTP của mình. DrFamilyOi không bao giờ hỏi mã OTP qua điện '
      'thoại, tin nhắn hay email.'),
  ('Cập nhật điều khoản',
      'Chúng tôi có thể cập nhật điều khoản này; bản cập nhật sẽ được thông báo trong ứng dụng và bạn cần đồng ý lại '
      'trước khi tiếp tục sử dụng.'),
];

const _termsBody =
    'DrFamilyOi là công cụ hỗ trợ tuân thủ điều trị, không thay thế chẩn đoán '
    'hay chỉ định của bác sĩ. Ứng dụng không đưa ra chẩn đoán y khoa và không '
    'thay thế việc thăm khám trực tiếp trong trường hợp khẩn cấp.\n\n'
    'Dữ liệu sức khoẻ của bạn (dị ứng, bệnh nền, chỉ số, đơn thuốc) được mã hoá '
    'khi lưu trữ và chỉ hiển thị cho: chính bạn, người nhà bạn cấp quyền, và '
    'dược sĩ trong thời gian phiên tư vấn đang diễn ra. Khi phiên tư vấn kết '
    'thúc, quyền xem của dược sĩ tự động chấm dứt.\n\n'
    'Bạn có quyền yêu cầu xuất toàn bộ dữ liệu cá nhân hoặc xoá tài khoản bất '
    'kỳ lúc nào trong mục Tài khoản & bảo mật. Yêu cầu xoá có thời gian chờ 30 '
    'ngày trước khi dữ liệu bị xoá vĩnh viễn; trong thời gian đó bạn có thể huỷ '
    'yêu cầu bằng cách đăng nhập lại.\n\n'
    'Phí tư vấn dược sĩ được hiển thị trước khi bạn xác nhận thanh toán và do '
    'máy chủ quyết định, không do ứng dụng trên máy bạn tính. Giao dịch thực '
    'hiện qua cổng thanh toán của bên thứ ba theo điều khoản riêng của họ.\n\n'
    'Cuộc trò chuyện với trợ lý AI được lưu để cải thiện chất lượng và có thể '
    'được ẩn danh hoá phục vụ huấn luyện mô hình. Trợ lý AI có thể trả lời sai; '
    'mọi quyết định dùng thuốc cần được dược sĩ hoặc bác sĩ xác nhận.\n\n'
    'Bạn chịu trách nhiệm giữ bí mật mật khẩu và mã OTP của mình. DrFamilyOi '
    'không bao giờ hỏi mã OTP qua điện thoại, tin nhắn hay email.\n\n'
    'Chúng tôi có thể cập nhật điều khoản này; bản cập nhật sẽ được thông báo '
    'trong ứng dụng và bạn cần đồng ý lại trước khi tiếp tục sử dụng.';

/// UC-03. Full text in a modal, with the agree button as the *last* widget
/// inside the scroll view.
///
/// ponytail: the layout is the gate — there is no scroll controller and no
/// "has reached the end" listener, because a button below the text simply
/// cannot be tapped before you scroll to it. Add the listener only if the
/// button ever has to live outside the scroll view.
Future<bool> showTermsDialog(BuildContext context) async {
  final agreed = await showDialog<bool>(
    context: context,
    builder: (ctx) => Dialog(
      backgroundColor: T.shell,
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 48),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 8, 8),
            child: Row(children: [
              Expanded(child: Text('Điều khoản sử dụng', style: serif(20, weight: FontWeight.w600))),
              IconButton(
                tooltip: 'Đóng',
                onPressed: () => Navigator.of(ctx).pop(false),
                icon: const Icon(PhosphorIconsRegular.x, size: 22, color: T.ink),
              ),
            ]),
          ),
          const Divider(),
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Điều khoản & Chính sách quyền riêng tư · bản 1.0', style: serif(14, weight: FontWeight.w600, color: T.n700)),
                const SizedBox(height: 12),
                Text(_termsBody, style: serif(15, color: T.ink, height: 1.6)),
                const SizedBox(height: 24),
                PrimaryButton('Tôi đã đọc và đồng ý', onTap: () => Navigator.of(ctx).pop(true)),
              ]),
            ),
          ),
        ],
      ),
    ),
  );
  return agreed ?? false;
}

class S47 extends StatefulWidget {
  const S47({super.key});
  @override
  State<S47> createState() => _S47State();
}

class _S47State extends State<S47> with AuthForm {
  // Huy 13/11: đọc toàn bộ điều khoản (gồm xử lý dữ liệu sức khoẻ) rồi đồng ý một lần ở cuối trang đọc.
  bool agreed = false;
  bool marketing = false;

  Future<void> _readTerms() async {
    final ok = await showTermsReader(context,
        title: 'Điều khoản sử dụng & quyền riêng tư', version: userTermsVersion, sections: userTermsSections);
    if (ok && mounted) setState(() => agreed = true);
  }

  void _create() {
    signUpDraft
      ..acceptedTerms = agreed
      ..acceptedHealthData = agreed
      ..acceptedMarketing = marketing;
    if (userModeOnboarding && supabaseReady) {
      run(() async {
        await completeUserMode();
        toast('Đã chuyển sang chế độ người dùng.');
        if (mounted) openUserMode();
      });
      return;
    }
    if (!supabaseReady) return go(context, 's06');
    run(() async {
      await createAccount();
      toast('Tạo tài khoản thành công. Chào mừng bạn đến với DrFamilyOi!');
      if (mounted) goRoot(context, 's06');
    });
  }

  @override
  Widget build(BuildContext context) {
    Widget check(String title, bool value, VoidCallback onTap, {String? note}) => Semantics(
          checked: value,
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(12),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Icon(value ? PhosphorIconsFill.checkSquare : PhosphorIconsRegular.square,
                    size: 26, color: value ? T.green : T.n500),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(title, style: serif(15, height: 1.45)),
                    if (note != null) Text(note, style: serif(13, color: T.n700, height: 1.4)),
                  ]),
                ),
              ]),
            ),
          ),
        );
    Widget tile(String label, String value) => Expanded(
          child: Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: T.ground, borderRadius: BorderRadius.circular(12)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(label, style: serif(13, color: T.n700)),
              const SizedBox(height: 4),
              Text(value, maxLines: 1, overflow: TextOverflow.ellipsis, style: serif(15, weight: FontWeight.w600)),
            ]),
          ),
        );
    final ready = agreed && !busy;
    final name = signUpDraft.fullName.trim();
    return AuthScaffold(
      title: 'Hoàn tất đăng ký',
      onBack: () => go(context, 's46'),
      progress: userModeOnboarding
          ? const StepDots(2, 2, label: 'Cam kết an toàn')
          : const StepDots(5, 5, label: 'Cam kết an toàn'),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Sẵn sàng khởi tạo tủ thuốc!', style: serif(20, weight: FontWeight.w600)),
          const SizedBox(height: 6),
          Text('Chỉ một bước cuối để dùng DrFamilyOi an toàn và kết nối gia đình bạn.',
              style: serif(16, color: T.n700, height: 1.5)),
          const SizedBox(height: 16),
          ShellCard(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                const Icon(PhosphorIconsRegular.userCircle, size: 40, color: T.green),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(name.isEmpty ? 'Tài khoản mới' : name, style: serif(18, weight: FontWeight.w600)),
                    Text('Chủ tài khoản', style: serif(14, color: T.n700)),
                  ]),
                ),
                const Tag('Chính'),
              ]),
              const SizedBox(height: 12),
              Row(children: [
                tile('Email', signUpDraft.email.isEmpty ? '—' : signUpDraft.email),
                const SizedBox(width: 8),
                tile('Gói dịch vụ', 'Miễn phí'),
              ]),
            ]),
          ),
          const SizedBox(height: 16),
          ShellCard(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                const Icon(PhosphorIconsRegular.handshake, size: 24, color: T.green),
                const SizedBox(width: 10),
                Expanded(child: Text('Cam kết & quyền riêng tư', style: serif(17, weight: FontWeight.w600))),
              ]),
              const SizedBox(height: 6),
              // Huy 13/11: one agreement, given at the end of the full terms (health data processing included).
              // Ticking it is the reader's job: you cannot agree to text you were never shown.
              KeyedSubtree(
                key: const ValueKey('s47-read-terms'),
                child: check(
                    'Tôi đã đọc và đồng ý với Điều khoản sử dụng & quyền riêng tư ($userTermsVersion), '
                    'gồm việc xử lý dữ liệu sức khoẻ để nhắc lịch và cảnh báo tương tác thuốc.',
                    agreed,
                    () => agreed ? setState(() => agreed = false) : _readTerms(),
                    note: agreed ? 'Đã đọc và đồng ý' : 'Chạm để đọc điều khoản'),
              ),
              check('Nhận tin khuyến mãi và mẹo sức khoẻ', marketing,
                  () => setState(() => marketing = !marketing),
                  note: 'Tuỳ chọn · tắt được bất cứ lúc nào trong Cài đặt'),
            ]),
          ),
          const SizedBox(height: 16),
          Panel(
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Icon(PhosphorIconsRegular.shieldCheck, size: 24, color: T.green),
              const SizedBox(width: 10),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('Bảo mật dữ liệu sức khoẻ', style: serif(15, weight: FontWeight.w600)),
                  Text('Đơn thuốc và hồ sơ của gia đình bạn được mã hoá; chỉ người bạn cho phép mới xem được.',
                      style: serif(14, color: T.n700, height: 1.45)),
                ]),
              ),
            ]),
          ),
          const SizedBox(height: 24),
          ErrorNote(error),
          PrimaryButton(busy ? 'Đang tạo tài khoản…' : 'Tạo tài khoản',
              icon: busy ? null : PhosphorIconsRegular.arrowRight,
              color: ready ? T.green : T.n400,
              onTap: ready ? _create : null),
          const SizedBox(height: 12),
          SecondaryButton('Đọc toàn văn điều khoản', icon: PhosphorIconsRegular.bookOpen, onTap: _readTerms),
        ],
      ),
    );
  }
}
