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

/// UnderlineField's twin that can actually be typed into. Same ink, same rules:
/// 1.5px ink underline when focused, 1px n400 when idle, red when errored.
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
    final line = bad ? T.red : (active ? T.ink : T.n400);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        microLabel(widget.label, color: bad ? T.red : T.n600, size: 10),
        const SizedBox(height: 8),
        Container(
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: line, width: active || bad ? 1.5 : 1)),
          ),
          child: Row(
            children: [
              if (widget.prefix != null) ...[widget.prefix!, const SizedBox(width: 8)],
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
                  cursorWidth: 1.5,
                  decoration: InputDecoration(
                    isDense: true,
                    border: InputBorder.none,
                    contentPadding: const EdgeInsets.only(bottom: 8),
                    hintText: widget.hint,
                    hintStyle: serif(16, color: T.n400),
                  ),
                ),
              ),
              if (widget.obscure)
                GestureDetector(
                  onTap: () => setState(() => _hidden = !_hidden),
                  child: Padding(
                    padding: const EdgeInsets.only(left: 8, bottom: 8),
                    child: PhosphorIcon(_hidden ? PhosphorIconsDuotone.eye : PhosphorIconsDuotone.eyeSlash,
                        size: 20, color: T.n500),
                  ),
                ),
            ],
          ),
        ),
        if (bad) ...[
          const SizedBox(height: 7),
          Text(widget.error!, style: serif(12, color: T.red, height: 1.35)),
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
        border: T.red,
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          PhosphorIcon(PhosphorIconsDuotone.warningCircle, size: 18, color: T.red),
          const SizedBox(width: 9),
          Expanded(child: Text(message!, style: serif(13, color: T.n800, height: 1.45))),
        ]),
      ),
    );
  }
}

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
    return Scaffold(
      backgroundColor: T.ground,
      body: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _decide,
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 34),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                    height: 5,
                    width: 64,
                    color: T.ink,
                    margin: const EdgeInsets.only(top: 24, bottom: 40)),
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
                  child: Text(
                      'Nhắc thuốc đúng giờ, cảnh báo an toàn và tư vấn dược sĩ — cho cả gia đình.',
                      style: serif(15, color: T.n800, height: 1.5)),
                ),
                const Spacer(flex: 3),
                Row(
                  children: [
                    PhosphorIcon(PhosphorIconsDuotone.circleNotch, size: 17, color: T.green),
                    const SizedBox(width: 10),
                    Expanded(
                        child: Text(
                            supabaseReady
                                ? 'Đang khôi phục phiên đăng nhập…'
                                : 'Chế độ prototype · chưa kết nối Supabase',
                            style: serif(12.5, color: T.n700))),
                  ],
                ),
                const SizedBox(height: 12),
                Stack(children: [
                  Container(height: 2, color: T.n300),
                  FractionallySizedBox(
                      widthFactor: 0.64, child: Container(height: 2, color: T.green)),
                ]),
                const SizedBox(height: 12),
                Text('v1.0 · Chạm để tiếp tục', style: serif(11.5, color: T.n600)),
                const SizedBox(height: 20),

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
    final screen = Screen(
      masthead: Masthead(
          kicker: 'AUTHENTICATION', title: 'Đăng nhập', back: switching),
      body: offline ? const ConnectionRetry(
        message: 'Kết nối Internet để đăng nhập.',
      ) : Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Đăng nhập bằng email đã đăng ký.', style: serif(14, color: T.n800, height: 1.5)),
          const SizedBox(height: 24),
          LiveField('Email', 'ban@email.com',
              controller: _email,
              keyboard: TextInputType.emailAddress,
              error: _emailError),
          const SizedBox(height: 20),
          LiveField('Mật khẩu', '••••••••', controller: _password, obscure: true),
          const SizedBox(height: 16),
          // ponytail: no "ghi nhớ đăng nhập" toggle — supabase_flutter persists the
          // session either way. Honouring an unchecked box means swapping the auth
          // local storage; add it when someone actually asks for shared devices.
          Align(
            alignment: Alignment.centerRight,
            child: GestureDetector(
              onTap: () => go(context, 's04'),
              child: Text('Quên mật khẩu?',
                  style: serif(13, color: T.ink, decoration: TextDecoration.underline)),
            ),
          ),
          const SizedBox(height: 24),
          ErrorNote(error),
          submitButton('Đăng nhập', offline ? null : _signIn),
          const SizedBox(height: 22),
          const LabeledDivider('hoặc'),
          const SizedBox(height: 20),
          SecondaryButton('Tiếp tục với Google', onTap: busy || offline ? null : google),
          const SizedBox(height: 28),
          Center(
            child: GestureDetector(
              onTap: () {
                pharmacistModePending = false;
                go(context, 's05');
              },
              child: RichText(
                text: TextSpan(style: serif(13, color: T.n700), children: [
                  const TextSpan(text: 'Chưa có tài khoản? '),
                  TextSpan(text: 'Đăng ký ngay',
                      style: serif(13, weight: FontWeight.w600, color: T.green)),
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
                text: TextSpan(style: serif(13, color: T.n700), children: [
                  const TextSpan(text: 'Hoặc '),
                  TextSpan(text: 'đăng ký làm dược sĩ?',
                      style: serif(13, weight: FontWeight.w600, color: T.green)),
                ]),
              ),
            ),
          ),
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
      width: 48,
      height: 56,
      textStyle: serif(24, weight: FontWeight.w600),
      decoration: BoxDecoration(
        border: Border.all(color: T.n300, width: 1),
        borderRadius: BorderRadius.circular(2),
      ),
    );
    return Screen(
      masthead: Masthead(
          kicker: switch (purpose) {
            OtpPurpose.signup => 'ĐĂNG KÝ · BƯỚC 2/5',
            OtpPurpose.recovery => 'OTP · UC-07',
            OtpPurpose.change => 'BẢO MẬT · UC-08',
          },
          title: 'Xác thực OTP',
          back: true,
          // 'change' came from S45 'change', which sits right below.
          onBack: () => switch (purpose) {
                // S05 đẩy S03 lên: lùi về đúng S05 đó (S05 giờ pop về S02 hoặc chế độ dược sĩ,
                // DFOI-324), không đẩy thêm một S05 mới.
                OtpPurpose.signup => Navigator.of(context).canPop()
                    ? Navigator.of(context).pop()
                    : go(context, 's05'),
                OtpPurpose.recovery => go(context, 's04'),
                OtpPurpose.change => back(context),
              }),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Nhập mã 6 số vừa gửi tới $email', style: serif(14, color: T.n800, height: 1.5)),
          const SizedBox(height: 24),
          // Column này là crossAxisAlignment.start và Pinput tự co theo nội
          // dung, nên không bọc thì 6 ô dính lề trái. Center giống hệt link
          // "Gửi lại mã" ngay dưới.
          Center(
            child: Pinput(
              length: 6,
              controller: _otp,
              keyboardType: TextInputType.number,
              defaultPinTheme: theme,
              focusedPinTheme: theme.copyWith(
                decoration: BoxDecoration(
                  color: T.greenTint,
                  border: Border.all(color: T.green, width: 1.5),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              submittedPinTheme: theme.copyWith(
                decoration: BoxDecoration(
                  border: Border.all(color: T.ink, width: 1.5),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              onCompleted: (_) => _verify(purpose, email),
            ),
          ),
          const SizedBox(height: 20),
          Center(
            child: GestureDetector(
              onTap: busy || !canResend ? null : () => _resend(purpose, email),
              child: Text(
                  canResend ? 'Gửi lại mã' : 'Gửi lại mã sau ${cooldown}s',
                  style: serif(13,
                      color: canResend ? T.ink : T.n600,
                      decoration: canResend
                          ? TextDecoration.underline
                          : TextDecoration.none)),
            ),
          ),
          const SizedBox(height: 28),
          ErrorNote(error),
          submitButton('Xác thực', () => _verify(purpose, email)),
          const SizedBox(height: 20),
          const InkRule(bottom: 12, color: T.n300),
          Row(children: [
            PhosphorIcon(PhosphorIconsDuotone.shieldCheck, size: 18, color: T.green),
            const SizedBox(width: 8),
            Expanded(
                child: Text('Mã bảo mật hết hạn sau 60 phút. Không chia sẻ với bất kỳ ai.',
                    style: serif(11.5, color: T.n600, height: 1.45))),
          ]),
          if (signup) ...[
            const SizedBox(height: 24),
            const StepDots(2, 5),
          ],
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
    return Screen(
      masthead: Masthead(
          kicker: 'RESET · UC-07',
          title: 'Quên mật khẩu',
          back: true,
          onBack: () => go(context, 's02')),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
              _byPhone
                  ? 'Nhập số điện thoại đã đăng ký để nhận mã đặt lại mật khẩu.'
                  : 'Nhập email đã đăng ký để nhận mã đặt lại mật khẩu.',
              style: serif(14, color: T.n800, height: 1.5)),
          const SizedBox(height: 24),
          if (_byPhone)
            LiveField('Số điện thoại', '0912 345 678',
                controller: _phone, keyboard: TextInputType.phone)
          else
            LiveField('Email', 'ban@email.com',
                controller: _email,
                keyboard: TextInputType.emailAddress,
                error: _emailError),
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(
              onPressed: () => setState(() {
                _byPhone = !_byPhone;
                error = null;
                _emailError = null;
              }),
              child: Text(
                _byPhone ? 'Dùng email' : 'Dùng số điện thoại',
                style: serif(13,
                    color: T.ink, decoration: TextDecoration.underline),
              ),
            ),
          ),
          const SizedBox(height: 16),
          ErrorNote(error),
          submitButton('Gửi mã', _send),
          const SizedBox(height: 20),
          Panel(
            bg: T.greenTint,
            border: T.green,
            child: Text(
                _byPhone
                    ? 'Mã gồm 6 chữ số và có hiệu lực trong 5 phút. Kiểm tra tin nhắn SMS của bạn.'
                    : 'Mã gồm 6 chữ số và có hiệu lực trong 60 phút. Kiểm tra hộp thư của bạn.',
                style: serif(13.5, color: T.n800, height: 1.5)),
          ),
          const SizedBox(height: 40),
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
    return Screen(
      masthead: Masthead(
          kicker: 'ĐĂNG KÝ · BƯỚC 1/5',
          title: 'Email',
          back: true,
          // Mở từ S02 (hoặc đè lên chế độ dược sĩ, DFOI-324) thì lùi về đúng chỗ đó.
          onBack: () => Navigator.of(context).canPop()
              ? Navigator.of(context).pop()
              : go(context, 's02')),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Email là tên đăng nhập của bạn. Chúng tôi gửi một mã 6 số tới địa chỉ này '
              'để xác thực trước khi bạn đặt mật khẩu.',
              style: serif(14, color: T.n800, height: 1.5)),
          const SizedBox(height: 24),
          LiveField('Email', 'ban@email.com',
              controller: _email,
              keyboard: TextInputType.emailAddress,
              error: _emailError),
          const SizedBox(height: 28),
          ErrorNote(error),
          submitButton('Gửi mã xác thực', _next),
          const SizedBox(height: 22),
          const LabeledDivider('hoặc'),
          const SizedBox(height: 20),
          SecondaryButton('Đăng ký với Google', onTap: busy ? null : google),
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
    final kicker = change ? 'BẢO MẬT · UC-08' : (reset ? 'RESET · UC-07' : 'ĐĂNG KÝ · BƯỚC 3/5');
    final title = change ? 'Đổi mật khẩu' : (reset ? 'Đặt lại mật khẩu' : 'Tạo mật khẩu');
    final p = _next.text;
    final ready = _ready(mode) && !busy;
    return Screen(
      masthead: Masthead(
          kicker: kicker,
          title: title,
          back: true,
          onBack: () => change ? _backToSettings() : go(context, reset ? 's04' : 's05')),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (askCurrent) ...[
            LiveField('Mật khẩu hiện tại', '••••••••', controller: _current, obscure: true),
            const SizedBox(height: 12),
            GestureDetector(
              onTap: busy ? null : _verifyByEmail,
              child: Text('Không nhớ mật khẩu hiện tại? Xác minh bằng mã qua email',
                  style: serif(13, color: T.ink, height: 1.45,
                      decoration: TextDecoration.underline)),
            ),
            const SizedBox(height: 22),
          ],
          LiveField('Mật khẩu mới', '••••••••••', controller: _next, obscure: true),
          const SizedBox(height: 22),
          LiveField('Xác nhận mật khẩu mới', '••••••••••', controller: _confirm, obscure: true),
          const SectionLabel('YÊU CẦU'),
          _rule('Tối thiểu 8 ký tự', hasMinLength(p)),
          _rule('Có chữ hoa và chữ thường', hasBothCases(p)),
          _rule('Có ít nhất một chữ số', hasDigit(p)),
          _rule('Hai ô mật khẩu phải trùng khớp', _matches),
          const SizedBox(height: 24),
          ErrorNote(error),
          PrimaryButton(
            busy
                ? 'Đang xử lý…'
                : (change ? 'Đổi mật khẩu' : (reset ? 'Đặt lại & đăng nhập' : 'Tiếp tục')),
            color: ready ? T.green : T.n400,
            onTap: ready ? () => _submit(mode) : null,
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
        decoration:
            const BoxDecoration(border: Border(bottom: BorderSide(color: T.n300, width: 1))),
        child: Row(children: [
          PhosphorIcon(ok ? PhosphorIconsDuotone.checkCircle : PhosphorIconsDuotone.circle,
              size: 17, color: ok ? T.green : T.n400),
          const SizedBox(width: 9),
          Text(text, style: serif(13, color: ok ? T.n800 : T.n600)),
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
    return Screen(
      masthead: Masthead(
          kicker: _mode ? 'CHẾ ĐỘ NGƯỜI DÙNG · BƯỚC 1/2' : 'ĐĂNG KÝ · BƯỚC 4/5',
          title: 'Thông tin cá nhân',
          back: true,
          // Dược sĩ chuyển chế độ: back là bỏ, về lại chế độ dược sĩ bên dưới.
          // No password in the draft means the Google path, which never saw S45.
          onBack: _mode
              ? () {
                  userModeOnboarding = false;
                  Navigator.of(context).pop();
                }
              : () => go(context, signUpDraft.password.isEmpty ? 's02' : 's45')),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
              'Tên và ngày sinh giúp dược sĩ tư vấn đúng liều. Bạn có thể sửa lại sau trong Hồ sơ.',
              style: serif(14, color: T.n800, height: 1.5)),
          const SizedBox(height: 24),
          LiveField('Họ và tên', 'Nguyễn Thị Lan',
              controller: _name, error: _nameError),
          const SizedBox(height: 22),
          LiveField('Số điện thoại', '0912 345 678',
              controller: _phone,
              keyboard: TextInputType.phone,
              error: _phoneError),
          const SizedBox(height: 22),
          LiveField('Ngày sinh', 'dd/mm/yyyy',
              controller: _dob, readOnly: true, onTap: _pickBirthday),
          const SectionLabel('GIỚI TÍNH'),
          Wrap(spacing: 10, runSpacing: 10, children: [
            for (final (i, g) in _genders.indexed)
              Chip2(g, selected: _gender == i, onTap: () => setState(() => _gender = i)),
          ]),
          const SizedBox(height: 28),
          ErrorNote(error),
          submitButton('Tiếp tục', _next),
          const SizedBox(height: 24),
          _mode ? const StepDots(1, 2) : const StepDots(4, 5),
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
  ('Ghi âm cuộc gọi tư vấn',
      'Cuộc gọi thoại/video giữa bạn và dược sĩ được ghi âm (chỉ âm thanh) để đảm bảo chất lượng tư vấn và giải quyết '
      'khiếu nại. Bản ghi được lưu tối đa 30 ngày; nếu có khiếu nại đang được xử lý thì giữ tới khi khiếu nại kết thúc. '
      'Chỉ Admin của DrFamilyOi được nghe bản ghi, và chỉ khi xử lý khiếu nại.'),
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
      backgroundColor: T.ground,
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 48),
      shape: const RoundedRectangleBorder(
        side: BorderSide(color: T.ink, width: 1),
        borderRadius: BorderRadius.zero,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(height: 4, color: T.ink),
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 14, 14, 12),
            child: Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  microLabel('ĐIỀU KHOẢN & CHÍNH SÁCH QUYỀN RIÊNG TƯ · v1.0',
                      color: T.green, size: 9.5),
                  const SizedBox(height: 6),
                  Text('Điều khoản sử dụng', style: serif(19, weight: FontWeight.w600)),
                ]),
              ),
              GestureDetector(
                onTap: () => Navigator.of(ctx).pop(false),
                behavior: HitTestBehavior.opaque,
                child: const Padding(
                  padding: EdgeInsets.all(6),
                  child: PhosphorIcon(PhosphorIconsDuotone.x, size: 20, color: T.n700),
                ),
              ),
            ]),
          ),
          Container(height: 1, color: T.n300),
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(18, 16, 18, 18),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(_termsBody, style: serif(13, color: T.n800, height: 1.65)),
                const SizedBox(height: 26),
                PrimaryButton('Tôi đã đọc và đồng ý',
                    onTap: () => Navigator.of(ctx).pop(true)),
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
    Widget check(String title, String sub, bool value, VoidCallback onTap,
            {bool required = true}) =>
        GestureDetector(
          onTap: onTap,
          behavior: HitTestBehavior.opaque,
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 13),
            decoration:
                const BoxDecoration(border: Border(bottom: BorderSide(color: T.n300, width: 1))),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              PhosphorIcon(value ? PhosphorIconsDuotone.checkSquare : PhosphorIconsDuotone.square,
                  size: 22, color: value ? T.green : T.n400),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    Flexible(
                        child:
                            Text(title, style: serif(15, weight: FontWeight.w600, height: 1.25))),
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
    final ready = agreed && !busy;
    return Screen(
      masthead: Masthead(
          kicker: userModeOnboarding ? 'CHẾ ĐỘ NGƯỜI DÙNG · BƯỚC 2/2' : 'ĐĂNG KÝ · BƯỚC 5/5',
          title: 'Điều khoản sử dụng',
          back: true,
          onBack: () => go(context, 's46')),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Đọc toàn bộ điều khoản, cuộn tới cuối và tích "đã đọc" để tiếp tục.',
              style: serif(14, color: T.n800, height: 1.5)),
          const SizedBox(height: 20),
          GestureDetector(
            key: const ValueKey('s47-read-terms'),
            onTap: _readTerms,
            behavior: HitTestBehavior.opaque,
            child: Panel(
              bg: T.greenTint,
              border: T.green,
              child: Row(children: [
                PhosphorIcon(agreed ? PhosphorIconsDuotone.checkCircle : PhosphorIconsDuotone.fileText,
                    size: 20, color: T.green),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('Điều khoản sử dụng & quyền riêng tư · $userTermsVersion',
                        style: serif(13.5, weight: FontWeight.w600, color: T.n800, height: 1.4)),
                    const SizedBox(height: 2),
                    Text(agreed ? 'Đã đọc và đồng ý' : 'Chạm để đọc điều khoản',
                        style: serif(12.5, color: agreed ? T.green : T.n700)),
                  ]),
                ),
                PhosphorIcon(PhosphorIconsDuotone.arrowUpRight, size: 18, color: T.green),
              ]),
            ),
          ),
          const SizedBox(height: 16),
          check('Nhận tin khuyến mãi', 'Có thể tắt bất cứ lúc nào trong Cài đặt.', marketing,
              () => setState(() => marketing = !marketing), required: false),
          const SizedBox(height: 24),
          ErrorNote(error),
          PrimaryButton(busy ? 'Đang tạo tài khoản…' : 'Tạo tài khoản',
              color: ready ? T.green : T.n400, onTap: ready ? _create : null),
          const SizedBox(height: 24),
          userModeOnboarding ? const StepDots(2, 2) : const StepDots(5, 5),
        ],
      ),
    );
  }
}
