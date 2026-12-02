// Group K — account, auth & compliance.
// Not in the design handoff: these close the shared use cases the UC document
// assigns to the Pharmacist actor (03 terms, 04 OTP, 06 Google sign-in,
// 07 reset password, 08 change password, 10 delete account, 11 data export,
// 12 unlink Google, 50 complaints).
//
// Mật khẩu và danh tính do Supabase Auth giữ — app không bao giờ tự băm mật
// khẩu hay tự sinh JWT.
import '../../prototype/design.dart' show ClinicalChoiceRow, ClinicalChoiceSheet, ClinicalConfirmation, ClinicalGlyph, ClinicalPageIntro, showClinicalConfirmation;
import '../../core/network/page_connection.dart';
import '../../core/widgets/terms_reader.dart';
import 'package:flutter/material.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show UserIdentity;
import '../../features/auth/auth_service.dart' as auth;
import '../../features/auth/resend_cooldown.dart';
import '../data/backend.dart';
import '../data/pharmacist_repo.dart';
import '../data/rules.dart';
import '../data/session.dart';
import '../design.dart';

/// Email đang đặt lại mật khẩu, mang qua p37 → p38 → p39.
/// ponytail: một biến thay vì route arguments — luồng ba màn, một lần dùng.
String _resetEmail = '';

/// 37 · Quên mật khẩu — request a reset code (UC 07).
class P37ForgotPassword extends StatefulWidget {
  const P37ForgotPassword({super.key});
  @override
  State<P37ForgotPassword> createState() => _P37ForgotPasswordState();
}

class _P37ForgotPasswordState extends State<P37ForgotPassword> {
  final _email = TextEditingController(text: _resetEmail);
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    // Điểm vào của luồng quên-mật-khẩu — dọn cờ wizard đăng ký ngay khi màn
    // này mở, không chờ tới lúc bấm gửi mã. Một `pharmSignupFlow` còn kẹt
    // `true` từ một lần đăng ký dược sĩ bỏ dở khiến p38 đọc `_email` từ
    // `signUpDraft` thay vì `_resetEmail`, và `_verify()` gọi
    // `verifySignUpOtp()` (OtpType.email) thay vì `verifyResetCode()`
    // (OtpType.recovery) — mã xác thực không bao giờ khớp (Defect A).
    clearPharmSignupFlow();
  }

  @override
  void dispose() {
    _email.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      _resetEmail = normalizeEmail(_email.text);
      await Auth.sendResetCode(_resetEmail);
      if (!mounted) return;
      go(context, 'p38');
    } on PharmError catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => PScreen(
        top: PharmTopBar(
          kicker: 'Quên mật khẩu',
          title: 'Quên mật khẩu',
          back: true,
          onBack: () => back(context),
        ),
        padding: const EdgeInsets.all(T.pageH),
        body: gap(17, [
          body(
              'Nhập email hành nghề đã đăng ký. Chúng tôi gửi mã 6 số để xác thực trước khi bạn đặt mật khẩu mới.'),
          Field.input('Email hành nghề',
              controller: _email,
              hint: 'ban@email.com',
              keyboardType: TextInputType.emailAddress,
              onChanged: (_) => setState(() {}),
              size: 17),
          const Panel(
            'Mã có hiệu lực 10 phút. Đổi mật khẩu sẽ đăng xuất mọi thiết bị khác. Ca tư vấn đang mở vẫn giữ nguyên.',
            icon: PhosphorIconsDuotone.clock,
            iconColor: T.primary,
          ),
        ]),
        footer: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ErrorNote(_error),
            Btn('Gửi mã xác thực',
                busy: _busy, enabled: isValidEmail(_email.text), onTap: _send),
            const SizedBox(height: 9),
            Btn('Dùng số điện thoại thay email',
                bg: Colors.transparent,
                fg: T.ink,
                border: T.ink,
                pad: 12,
                size: 13.5,
                onTap: () => notify(context,
                    'Đặt lại qua SMS sẽ mở khi số điện thoại được bật trong Supabase Auth.')),
          ],
        ),
      );
}

/// 38 · Xác thực OTP — shared verify step for register & reset (UC 04).
class P38Otp extends StatefulWidget {
  const P38Otp({super.key});
  @override
  State<P38Otp> createState() => _P38OtpState();
}

// Cùng giới hạn 60s mỗi user của Supabase như S03 — p50, p40 (và p37) gửi mã
// rồi mới mở màn này, nên đếm từ lúc vào. Xem ResendCooldown.
class _P38OtpState extends State<P38Otp> with ResendCooldown {
  String _code = '';
  bool _busy = false;
  String? _error;

  /// Email đang xác thực: luồng đăng ký dùng bản nháp dùng chung với app
  /// người dùng, luồng quên mật khẩu dùng biến của riêng account.dart.
  String get _email => pharmSignupFlow ? auth.signUpDraft.email : _resetEmail;

  Future<void> _verify() async {
    if (_code.length != 6) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (pharmSignupFlow) {
        // Xác thực xong là tài khoản ra đời, và phiên mở ra ở đây chính là thứ
        // cho hai bước sau ghi mật khẩu và tên vào.
        await auth.verifySignUpOtp(_email, _code);
      } else {
        await Auth.verifyResetCode(email: _email, token: _code);
      }
      if (!mounted) return;
      if (pharmSignupFlow) {
        go(context, 'p39');
      } else {
        // Mã recovery dùng một lần: p39 thay chỗ p38, để back ở p39 về thẳng
        // p40 chứ không về một ô mã đã tiêu. leavePasswordFlow() vẫn về đúng
        // màn đã mở p40.
        goReplace(context, 'p39');
      }
    } on PharmError catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted) setState(() => _error = 'Mã xác thực không đúng.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _resend() async {
    try {
      if (pharmSignupFlow) {
        await auth.sendSignUpOtp(_email);
      } else {
        await Auth.sendResetCode(_email);
      }
      if (!mounted) return;
      setState(startCooldown);
      notify(context, 'Đã gửi lại mã.');
    } on PharmError catch (e) {
      if (mounted) notify(context, e.message, bad: true);
    } catch (_) {
      if (mounted) notify(context, 'Không gửi lại được mã.', bad: true);
    }
  }

  @override
  Widget build(BuildContext context) => PScreen(
        top: PharmTopBar(
          kicker: pharmSignupFlow ? 'Đăng ký · bước 2/5' : 'Xác minh mã',
          title: 'Xác thực danh tính',
          back: true,
          onBack: () => back(context),
        ),
        padding: const EdgeInsets.all(T.pageH),
        body: gap(18, [
          RichText(
            text: TextSpan(
              style: serif(14, height: 1.55, color: T.n800),
              children: [
                const TextSpan(text: 'Mã 6 số đã gửi tới '),
                TextSpan(
                    text: _email.isEmpty ? 'email đã đăng ký' : _email,
                    style: serif(14,
                        weight: FontWeight.w600, height: 1.55, color: T.n800)),
                const TextSpan(text: '. Nhập mã để tiếp tục.'),
              ],
            ),
          ),
          OtpInput(
            onChanged: (code) => setState(() => _code = code),
            onCompleted: (_) => _verify(),
          ),
          Row(
            children: [
              Expanded(
                child: Text('Không nhận được mã?',
                    style: serif(13, color: T.n700)),
              ),
              canResend
                  ? LinkBtn('Gửi lại', size: 13, onTap: _resend)
                  : Text('Gửi lại sau ${cooldown}s',
                      style: serif(13, color: T.n600)),
            ],
          ),
          const Panel.alert(
              'Không ai từ DrFamilyOi hỏi mã này qua điện thoại hay tin nhắn. Nếu có, hãy báo trong Hỗ trợ.'),
        ]),
        footer: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ErrorNote(_error),
            Btn('Xác nhận',
                busy: _busy, enabled: _code.length == 6, onTap: _verify),
          ],
        ),
      );
}

/// 39 · Đặt mật khẩu mới — after OTP (UC 07, BR-06).
class P39NewPassword extends StatefulWidget {
  const P39NewPassword({super.key});
  @override
  State<P39NewPassword> createState() => _P39NewPasswordState();
}

class _P39NewPasswordState extends State<P39NewPassword> {
  final _password = TextEditingController();
  final _confirm = TextEditingController();
  bool _busy = false;
  bool _reused = false;
  String? _error;

  @override
  void dispose() {
    _password.dispose();
    _confirm.dispose();
    super.dispose();
  }

  PasswordRules get _rules =>
      PasswordRules.of(_password.text, notReused: !_reused);

  bool get _matches =>
      _confirm.text.isNotEmpty && _confirm.text == _password.text;

  Future<void> _save() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (pharmSignupFlow) {
        // Wizard đăng ký: mật khẩu chỉ vào bản nháp. createAccount() ở p41 mới
        // là chỗ ghi nó lên Supabase, cùng một lượt với tên — đúng như S45/S47
        // của app người dùng. Ghi ngay ở đây thì bỏ dở p51 sẽ để lại một tài
        // khoản có mật khẩu mà không có tên, tức là không phân biệt được với
        // tài khoản đã đăng ký xong.
        auth.signUpDraft.password = _password.text;
        if (!mounted) return;
        go(context, 'p51');
        return;
      }
      // Ngoài wizard, p39 chỉ tới được từ p40 — đang đăng nhập, đang ở trong
      // chế độ dược sĩ (chưa có phiên thì chế độ này chỉ mở p50). Mã ở p38 đã
      // xác minh chủ tài khoản, nên máy này giữ phiên như p40; các máy khác
      // bị đăng xuất như panel bên dưới hứa. Trước đây đăng xuất cả máy này
      // rồi bắt đăng nhập lại bằng đúng mật khẩu vừa đặt.
      await Auth.setNewPassword(_password.text);
      if (!mounted) return;
      notify(context, 'Đã lưu mật khẩu mới.');
      leavePasswordFlow(context);
    } on PharmError catch (e) {
      if (!mounted) return;
      // Supabase là bên duy nhất biết mật khẩu cũ — luật "không trùng" chỉ
      // hiện ra sau khi nó từ chối.
      setState(() {
        _reused = e.message.contains('khác mật khẩu');
        _error = e.message;
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final rules = _rules;
    return PScreen(
      top: PharmTopBar(
        kicker: pharmSignupFlow ? 'Đăng ký · bước 3/5' : 'Mật khẩu mới',
        title: pharmSignupFlow ? 'Đặt mật khẩu' : 'Đặt mật khẩu mới',
        back: true,
        onBack: () => back(context),
      ),
      padding: const EdgeInsets.all(T.pageH),
      body: gap(17, [
        Field.input('Mật khẩu mới',
            required: true,
            controller: _password,
            hint: '••••••••••••',
            obscure: true,
            onChanged: (_) => setState(() => _reused = false),
            size: 17),
        Field.input('Nhập lại mật khẩu mới',
            required: true,
            controller: _confirm,
            hint: '••••••••••••',
            obscure: true,
            onChanged: (_) => setState(() {}),
            error: _confirm.text.isNotEmpty && !_matches
                ? 'Hai ô mật khẩu chưa khớp.'
                : null,
            size: 17),
        Column(
          children: [
            _Rule('Ít nhất ${PasswordRules.minLength} ký tự', rules.longEnough),
            _Rule('Có chữ hoa, chữ thường và số', rules.mixedCase),
            _Rule('Khác mật khẩu đang dùng', rules.notReused),
          ],
        ),
        const Panel.neutral(
            'Sau khi đổi, mọi thiết bị khác bị đăng xuất. Ca tư vấn đang mở vẫn giữ nguyên và cần đăng nhập lại để tiếp tục.'),
      ]),
      footer: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ErrorNote(_error),
          Btn(pharmSignupFlow ? 'Tiếp tục' : 'Lưu mật khẩu mới',
              busy: _busy, enabled: rules.ok && _matches, onTap: _save),
        ],
      ),
    );
  }
}

/// Các màn của luồng mật khẩu khi đang đăng nhập: p40 → (p37) → p38 → p39.
const _passwordFlowRoutes = {'p37', 'p38', 'p39', 'p40'};

/// Lưu mật khẩu mới xong thì về đúng màn đã mở p40 — p36 Cài đặt hoặc màn Tài
/// khoản — trong Navigator lồng của chế độ dược sĩ, không để lại màn nhập mã
/// đã dùng trên ngăn xếp. Không gọi goHome(): người này chưa từng ra khỏi app.
void leavePasswordFlow(BuildContext context) => Navigator.of(context).popUntil(
    (r) => r.isFirst || !_passwordFlowRoutes.contains(r.settings.name));

class _Rule extends StatelessWidget {
  final String text;
  final bool ok;
  const _Rule(this.text, this.ok);
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Row(
          children: [
            PhosphorIcon(ok ? PhosphorIconsDuotone.checkCircle : PhosphorIconsDuotone.circle,
                size: 16, color: ok ? T.primary : T.n400),
            const SizedBox(width: 8),
            Expanded(
                child: Text(text,
                    style: serif(12.5, color: ok ? T.n800 : T.n600))),
          ],
        ),
      );
}

/// 40 · Đổi mật khẩu — while signed in (UC 08).
/// Xác thực lại mật khẩu hiện tại trước, để một máy bị bỏ quên không đổi được.
class P40ChangePassword extends StatefulWidget {
  const P40ChangePassword({super.key});
  @override
  State<P40ChangePassword> createState() => _P40ChangePasswordState();
}

class _P40ChangePasswordState extends State<P40ChangePassword> {
  final _current = TextEditingController();
  final _password = TextEditingController();
  final _confirm = TextEditingController();
  bool _busy = false;
  bool _sending = false;
  String? _error;

  @override
  void dispose() {
    for (final c in [_current, _password, _confirm]) {
      c.dispose();
    }
    super.dispose();
  }

  bool get _ready =>
      _current.text.isNotEmpty &&
      PasswordRules.of(_password.text).ok &&
      _confirm.text == _password.text;

  /// Không nhớ mật khẩu hiện tại (hoặc chưa từng có — tài khoản chỉ đăng nhập
  /// Google): mã 6 số gửi tới email của chính tài khoản đứng thay nó, rồi
  /// p38 → p39 như luồng quên mật khẩu, và p39 đưa về lại đây. Email lấy từ
  /// phiên chứ không cho gõ như p37, để mã chỉ tới hộp thư của người đang đăng
  /// nhập — gõ email khác thì xác thực xong phiên chuyển sang tài khoản khác.
  ///
  /// Không dùng reauthenticate(): nó gửi template "Reauthentication", chưa
  /// dựng như ba template trong docs/, nên người dùng nhận link thay vì mã.
  Future<void> _verifyByEmail() async {
    final email = Backend.user?.email ?? currentSession.value.email;
    if (email.isEmpty) {
      setState(() => _error = 'Tài khoản chưa có email để nhận mã.');
      return;
    }
    setState(() {
      _sending = true;
      _error = null;
    });
    try {
      var resent = true;
      try {
        await Auth.sendResetCode(email);
      } on PharmError catch (e) {
        // Bấm lại trong vòng 60s (vd. lùi từ p38 rồi bấm lần nữa): Supabase
        // không gửi mã mới, nhưng mã vừa gửi vẫn dùng được — vào p38 nhập mã
        // đó, đếm ngược nốt số giây còn lại thay vì báo lỗi.
        final wait = e.retryAfter;
        if (wait == null) rethrow;
        ResendCooldown.startNextAt(wait);
        resent = false;
      }
      if (!mounted) return;
      // p38/p39 đọc hai thứ này để biết đây là luồng mật khẩu, không phải
      // wizard đăng ký — cùng việc p37 làm ở initState/_send.
      clearPharmSignupFlow();
      _resetEmail = email;
      if (!resent) notify(context, 'Mã gửi lúc nãy tới $email vẫn dùng được.');
      go(context, 'p38');
    } on PharmError catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _save() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await Auth.changePassword(
          currentPassword: _current.text, newPassword: _password.text);
      if (!mounted) return;
      notify(context, 'Đã lưu mật khẩu mới.');
      back(context);
    } on PharmError catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => PScreen(
        top: PharmTopBar(
          kicker: 'Đổi mật khẩu',
          title: 'Đổi mật khẩu',
          back: true,
          onBack: () => back(context),
        ),
        padding: const EdgeInsets.all(T.pageH),
        body: gap(17, [
          Field.input('Mật khẩu hiện tại',
              controller: _current,
              hint: '••••••••••',
              obscure: true,
              onChanged: (_) => setState(() {}),
              size: 17),
          Field.input('Mật khẩu mới',
              controller: _password,
              hint: '••••••••••••',
              obscure: true,
              onChanged: (_) => setState(() {}),
              size: 17),
          Field.input('Nhập lại mật khẩu mới',
              controller: _confirm,
              hint: '••••••••••••',
              obscure: true,
              onChanged: (_) => setState(() {}),
              error: _confirm.text.isNotEmpty && _confirm.text != _password.text
                  ? 'Hai ô mật khẩu chưa khớp.'
                  : null,
              size: 17),
          if (_password.text.isNotEmpty && !PasswordRules.of(_password.text).ok)
            Text(
                'Mật khẩu cần ít nhất ${PasswordRules.minLength} ký tự, có chữ hoa, chữ thường và số.',
                style: serif(11.5, color: T.n700, height: 1.45)),
          Align(
            alignment: Alignment.centerLeft,
            child: LinkBtn(
                _sending
                    ? 'Đang gửi mã…'
                    : 'Không nhớ mật khẩu hiện tại? Xác minh bằng mã qua email',
                onTap: _sending || _busy ? null : _verifyByEmail),
          ),
          const Panel(
            'Đổi mật khẩu sẽ thu hồi phiên đăng nhập trên các thiết bị khác. Máy này vẫn giữ đăng nhập.',
            icon: PhosphorIconsDuotone.shieldCheck,
            iconColor: T.primary,
          ),
        ]),
        footer: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ErrorNote(_error),
            Btn('Lưu mật khẩu mới',
                // Không lưu trong lúc đang gửi mã: hai lời gọi Auth chồng nhau.
                busy: _busy, enabled: _ready && !_sending, onTap: _save),
          ],
        ),
      );
}

/// 41 · Điều khoản & quyền riêng tư — consent record (UC 03, BR-04).
///
/// Hai vai: bước 5/5 của wizard đăng ký (tạo tài khoản rồi đi tiếp sang hồ sơ
/// hành nghề), và một màn đọc lại mở từ p36. `pharmSignupFlow` phân biệt.
class P41Terms extends StatefulWidget {
  const P41Terms({super.key});

  static const version = 'v2.2';

  @override
  State<P41Terms> createState() => _P41TermsState();
}

class _P41TermsState extends State<P41Terms> {
  bool _busy = false;
  String? _error;

  Future<void> _accept() async {
    ApplicationDraft.current.termsAccepted = true;

    if (!pharmSignupFlow) return back(context);

    auth.signUpDraft.acceptedTerms = true;
    if (!auth.supabaseReady) {
      clearPharmSignupFlow();
      return goRoot(context, 'p03');
    }

    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      // Tài khoản auth đã ra đời ở bước OTP; đây là chỗ biến nó thành tài khoản
      // dùng được — mật khẩu, tên, hồ sơ sức khoẻ. `createAccount()` kết thúc
      // bằng `signUpDraft.clear()`, nên một khi dòng này chạy xong, tài khoản
      // đã có thật rồi — lỗi từ đây trở đi không còn là "không tạo được tài
      // khoản" nữa.
      await auth.createAccount();
    } catch (e) {
      // createAccount() chưa chạy xong: draft còn nguyên, bấm lại nút vẫn thử
      // đúng dữ liệu cũ. authErrorText() là hàm dịch lỗi Supabase → tiếng
      // Việt app người dùng đã dùng (auth_screens.dart, screens_profile.dart)
      // — một người bị chặn rate limit cần biết đúng vậy, không phải bị bảo
      // "kiểm tra kết nối".
      if (mounted) {
        setState(() {
          _error = auth.authErrorText(e);
          _busy = false;
        });
      }
      return;
    }

    // Tài khoản đã tạo xong. Auth.resolve() chỉ làm mới phiên dược sĩ cục bộ —
    // không phải một phần của việc tạo tài khoản — nên lỗi ở đây (mất mạng
    // đúng lúc request tạo tài khoản vừa xong) không được báo lại là "không
    // tạo được tài khoản": báo vậy thì signUpDraft đã rỗng, bấm lại nút gọi
    // createAccount() với password: '' và fullName: '', GoTrue từ chối mãi
    // mãi và không có đường nào thoát ngoài bỏ cả wizard (Defect B). Bỏ qua
    // lỗi và đi tiếp — Auth.listen() (main.dart) tự phân giải lại phiên ở lần
    // đổi trạng thái auth kế tiếp.
    try {
      await Auth.resolve();
    } catch (e) {
      debugPrint('P41Terms: Auth.resolve() lỗi sau khi tạo tài khoản xong, bỏ qua ($e)');
    }

    if (!mounted) return;
    clearPharmSignupFlow();
    setState(() => _busy = false);
    notify(context, 'Tạo tài khoản thành công. Tiếp tục nộp hồ sơ hành nghề.');
    goRoot(context, 'p03');
  }

  // Huy 13/11: đọc toàn bộ điều khoản trên một trang, cuộn tới cuối, tích "đã đọc" rồi đồng ý một lần.
  Future<void> _read() async {
    final ok = await showTermsReader(context,
        title: 'Điều khoản & quyền riêng tư dành cho dược sĩ',
        version: P41Terms.version,
        sections: pharmacistTermsSections,
        agreeLabel: pharmSignupFlow ? 'Đồng ý & tạo tài khoản' : 'Đồng ý');
    if (ok && mounted) await _accept();
  }

  @override
  Widget build(BuildContext context) {
    final accepted = !pharmSignupFlow && ApplicationDraft.current.termsAccepted;
    return PScreen(
      top: PharmTopBar(
        kicker: pharmSignupFlow ? 'Đăng ký · bước 5/5' : 'Điều khoản',
        title: 'Điều khoản & quyền riêng tư',
        back: true,
        onBack: () => back(context),
        trailing: pharmSignupFlow ? 'Bước 5/5' : null,
      ),
      padding: const EdgeInsets.fromLTRB(T.pageH, 18, T.pageH, 16),
      body: PharmTabContent(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (pharmSignupFlow) ...[steps(5, of: 5), const SizedBox(height: 16)],
            _TermsHero(accepted: accepted),
            const SizedBox(height: 18),
            SectionHead('Bạn cam kết ${pharmacistTermsSections.length} điều',
                trailing: Text('Tóm tắt', style: serif(13, color: T.n700))),
            const SizedBox(height: 4),
            ShellCard(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
              child: Column(children: [
                for (final (i, (title, text)) in pharmacistTermsSections.indexed)
                  _Clause(i + 1, title, text,
                      icon: _clauseIcons[i % _clauseIcons.length],
                      last: i == pharmacistTermsSections.length - 1),
              ]),
            ),
            const SizedBox(height: 16),
            const _HowToAgree(),
          ],
        ),
      ),
      footer: PharmTabContent(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ErrorNote(_error),
            Btn(pharmSignupFlow ? 'Đọc toàn bộ & đồng ý' : (accepted ? 'Đọc lại điều khoản' : 'Đọc điều khoản'),
                key: const ValueKey('p41-read-terms'),
                icon: PhosphorIconsRegular.bookOpenText,
                busy: _busy,
                onTap: _read),
          ],
        ),
      ),
    );
  }

  static const _clauseIcons = <IconData>[
    PhosphorIconsRegular.shieldCheck,
    PhosphorIconsRegular.archive,
    PhosphorIconsRegular.stethoscope,
    PhosphorIconsRegular.handCoins,
    PhosphorIconsRegular.identificationCard,
    PhosphorIconsRegular.arrowCounterClockwise,
  ];
}

/// Khối mở đầu của P41: logo, lời dẫn và phiên bản đang hiệu lực.
class _TermsHero extends StatelessWidget {
  final bool accepted;
  const _TermsHero({required this.accepted});

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.fromLTRB(18, 18, 18, 16),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(22),
          gradient: const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [T.tint, T.tint2],
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              Container(
                width: 52,
                height: 52,
                padding: const EdgeInsets.all(8),
                decoration: const BoxDecoration(color: T.shell, shape: BoxShape.circle),
                child: Image.asset('assets/images/logo.png',
                    fit: BoxFit.contain,
                    errorBuilder: (_, _, _) =>
                        const Icon(PhosphorIconsRegular.firstAidKit, size: 26, color: T.primary)),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('Cam kết hành nghề', style: serif(19, weight: FontWeight.w700, height: 1.2)),
                  const SizedBox(height: 2),
                  Text('Dành cho dược sĩ cộng tác DrFamilyOi', style: serif(13, color: T.n700)),
                ]),
              ),
            ]),
            const SizedBox(height: 14),
            Text(
                'Điều khoản bảo vệ bệnh nhân, bạn và nền tảng. Đọc kỹ trước khi đồng ý — bản đồng ý được lưu '
                'kèm phiên bản và thời điểm.',
                style: serif(14, color: T.n800, height: 1.5)),
            const SizedBox(height: 12),
            Wrap(spacing: 8, runSpacing: 8, children: [
              _pill(PhosphorIconsRegular.sealCheck, 'Phiên bản ${P41Terms.version} · đang hiệu lực'),
              if (accepted) _pill(PhosphorIconsRegular.checkCircle, 'Bạn đã đồng ý'),
            ]),
          ],
        ),
      );

  static Widget _pill(IconData icon, String text) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(color: T.shell, borderRadius: BorderRadius.circular(99)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, size: 15, color: T.primary),
          const SizedBox(width: 5),
          Flexible(child: Text(text, style: serif(13, weight: FontWeight.w600, color: T.ink))),
        ]),
      );
}

/// Ba bước đồng ý: mở bản đầy đủ → cuộn tới cuối → tích "đã đọc".
class _HowToAgree extends StatelessWidget {
  const _HowToAgree();

  @override
  Widget build(BuildContext context) {
    const items = [
      (PhosphorIconsRegular.bookOpenText, 'Mở bản đầy đủ'),
      (PhosphorIconsRegular.arrowDown, 'Cuộn tới cuối'),
      (PhosphorIconsRegular.checkSquare, 'Tích "đã đọc"'),
    ];
    return ShellCard(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Cách đồng ý', style: serif(15, weight: FontWeight.w700)),
        const SizedBox(height: 12),
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          for (final (i, (icon, label)) in items.indexed) ...[
            if (i > 0)
              const Padding(
                padding: EdgeInsets.only(top: 12),
                child: Icon(PhosphorIconsRegular.caretRight, size: 14, color: T.n400),
              ),
            Expanded(
              child: Column(children: [
                Container(
                  width: 40,
                  height: 40,
                  alignment: Alignment.center,
                  decoration: const BoxDecoration(color: T.tint, shape: BoxShape.circle),
                  child: Icon(icon, size: 19, color: T.primary),
                ),
                const SizedBox(height: 6),
                Text(label, textAlign: TextAlign.center, style: serif(13, color: T.n800, height: 1.3)),
              ]),
            ),
          ],
        ]),
      ]),
    );
  }
}

/// Điều khoản dược sĩ (P41), đọc trong [showTermsReader].
const pharmacistTermsSections = <TermsSection>[
  ('Xử lý dữ liệu y tế của bệnh nhân',
      'Bạn chỉ xem hồ sơ bệnh nhân trong phạm vi phiên tư vấn đang diễn ra. Quyền xem bị thu hồi ngay khi phiên kết '
      'thúc và mọi lần mở hồ sơ đều được ghi nhật ký.'),
  ('Lưu trữ nội dung tư vấn',
      'Tin nhắn, ghi chú và lời khuyên được lưu tối thiểu 5 năm theo quy định hồ sơ hành nghề.'),
  ('Trách nhiệm chuyên môn',
      'Bạn tư vấn trong phạm vi hành nghề dược. Trường hợp cần chẩn đoán phải chuyển sang bác sĩ.'),
  ('Thù lao & hợp đồng cộng tác',
      'Bạn nhận phần phí của từng phiên tư vấn trả phí sau phí nền tảng, và khoản cố định cho mỗi cuộc gọi theo gói. '
      'Hệ thống tự chuyển khoản từ ngày 05 hằng tháng cho các phiên của tháng trước.'),
  ('Giấy tờ hành nghề',
      'CCHN, CCCD và thông tin nhận tiền được lưu riêng tư, chỉ quản trị viên thẩm định xem được.'),
  ('Rút lại chấp thuận',
      'Rút lại chấp thuận đồng nghĩa với việc ngừng nhận tư vấn. Lịch sử phiên và các kỳ thanh toán vẫn xem được.'),
];

class _Clause extends StatelessWidget {
  final int number;
  final String title;
  final String text;
  final IconData icon;
  final bool last;
  const _Clause(this.number, this.title, this.text, {required this.icon, this.last = false});

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(vertical: 13),
        decoration: BoxDecoration(
            border: last ? null : const Border(bottom: BorderSide(color: T.n200))),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Stack(clipBehavior: Clip.none, children: [
            Container(
              width: 38,
              height: 38,
              alignment: Alignment.center,
              decoration: BoxDecoration(color: T.tint, borderRadius: BorderRadius.circular(12)),
              child: Icon(icon, size: 19, color: T.primary),
            ),
            Positioned(
              right: -5,
              top: -5,
              child: Container(
                width: 18,
                height: 18,
                alignment: Alignment.center,
                decoration: const BoxDecoration(color: T.primary, shape: BoxShape.circle),
                child: Text('$number',
                    style: serif(11, weight: FontWeight.w700, color: Colors.white, height: 1)),
              ),
            ),
          ]),
          const SizedBox(width: 13),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: serif(14.5, weight: FontWeight.w700, height: 1.3)),
              const SizedBox(height: 3),
              Text(text,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: serif(13, color: T.n700, height: 1.45)),
            ]),
          ),
        ]),
      );
}

/// 42 · Tài khoản & bảo mật — unlink Google, change password. Xuất dữ liệu và xoá tài khoản
/// đã bỏ theo quyết định của nhóm (18/11/2026).
class P42DataAccount extends StatefulWidget {
  const P42DataAccount({super.key});
  @override
  State<P42DataAccount> createState() => _P42DataAccountState();
}

class _P42DataAccountState extends State<P42DataAccount> {
  List<UserIdentity> _identities = const [];
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final identities = await Auth.identities();
      if (!mounted) return;
      setState(() {
        _identities = identities;
      });
    } on PharmError catch (e) {
      if (mounted) notify(context, e.message, bad: true);
    }
  }

  Future<void> _run(Future<void> Function() action, String done) async {
    setState(() => _busy = true);
    try {
      await action();
      if (!mounted) return;
      notify(context, done);
      await _load();
    } on PharmError catch (e) {
      if (mounted) notify(context, e.message, bad: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _unlink(UserIdentity identity) async {
    // Gỡ liên kết khi đó là cách đăng nhập duy nhất sẽ khoá tài khoản ra ngoài.
    if (_identities.length < 2) {
      notify(context,
          'Đặt mật khẩu thường trước khi gỡ liên kết, nếu không bạn sẽ mất quyền truy cập.',
          bad: true);
      return;
    }
    final ok = await showClinicalConfirmation(
      context,
      const ClinicalConfirmation(
        title: 'Gỡ liên kết Google?',
        message: 'Sau khi gỡ liên kết, bạn đăng nhập bằng email và mật khẩu.',
        confirmLabel: 'Gỡ liên kết',
        destructive: true,
      ),
    );
    if (!mounted || ok != true || _busy) return;
    await _run(() => Auth.unlink(identity), 'Đã gỡ liên kết.');
  }

  @override
  Widget build(BuildContext context) {
    final google =
        _identities.where((i) => i.provider == 'google').firstOrNull;

    return PScreen(
      top: PharmTopBar(
        kicker: 'Account · UC-21',
        title: 'Tài khoản & bảo mật',
        back: true,
        onBack: () => back(context),
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const ClinicalPageIntro(
            title: 'Quản lý quyền truy cập',
            description: 'Kiểm tra cách bạn đăng nhập vào tài khoản dược sĩ.',
            icon: PhosphorIconsRegular.shieldCheck,
          ),
          const SizedBox(height: 16),
          ShellCard(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                const ClinicalGlyph(PhosphorIconsRegular.googleLogo),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('Google', style: serif(16, weight: FontWeight.w700)),
                    Text(
                      google == null ? 'Chưa liên kết' : '${google.identityData?['email'] ?? currentSession.value.email}',
                      style: serif(14, color: T.n700, height: 1.45),
                    ),
                  ]),
                ),
              ]),
              if (google != null)
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: TextButton(
                    onPressed: _busy ? null : () => _unlink(google),
                    child: const Text('Gỡ liên kết'),
                  ),
                ),
              const SizedBox(height: 8),
              const Divider(height: 1),
              const SizedBox(height: 8),
              NavRow('Đổi mật khẩu', onTap: () => go(context, 'p40')),
            ]),
          ),
        ],
      ),
    );
  }
}

/// 43 · Khiếu nại & hỗ trợ — submit and track complaints (UC 50).
class P43Complaints extends StatefulWidget {
  const P43Complaints({super.key});
  @override
  State<P43Complaints> createState() => _P43ComplaintsState();
}

class _P43ComplaintsState extends State<P43Complaints> {
  static const _topics = [
    'Thanh toán',
    'Lịch hẹn',
    'Bệnh nhân',
    'Đánh giá',
    'Tạm ngưng tài khoản',
    'Kỹ thuật',
  ];
  static const _minChars = 20;
  static const _maxChars = 1000;

  final _form = GlobalKey<FormState>();
  final _reference = TextEditingController();
  final _reason = TextEditingController();
  String? _topic;
  late Future<List<Complaint>> _complaints = PharmacistRepo.complaints();
  bool _composing = false;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _reference.dispose();
    _reason.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    final next = PharmacistRepo.complaints();
    setState(() => _complaints = next);
    try {
      await next;
    } catch (_) {
      // The FutureBuilder displays the error and gives the user a retry action.
    }
  }

  Future<void> _submit() async {
    if (_busy || _form.currentState?.validate() != true) return;
    final topic = _topic!;
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final reference = _reference.text.trim();
      await PharmacistRepo.fileComplaint(
        topic: topic,
        reason: _reason.text.trim(),
        reference: reference.isEmpty ? null : reference,
      );
      if (!mounted) return;
      _reason.clear();
      _reference.clear();
      setState(() {
        _topic = null;
        _composing = false;
      });
      notify(context, 'Đã gửi khiếu nại. Bạn có thể theo dõi tại đây.');
      await _refresh();
    } on PharmError catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  static Pill _status(String status) => switch (status) {
    'RESOLVED' => const Pill('Đã giải quyết'),
    'CLOSED' => const Pill.neutral('Đã đóng'),
    'IN_PROGRESS' => const Pill('Đang xử lý'),
    _ => const Pill.neutral('Đang chờ'),
  };

  Widget _report(Complaint c) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 14),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Padding(
          padding: EdgeInsets.only(top: 2),
          child: ExcludeSemantics(
            child: ClinicalGlyph(PhosphorIconsRegular.chatText, size: 38),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(c.topic, style: serif(15, weight: FontWeight.w700)),
              const SizedBox(height: 4),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  Text(
                    c.reference?.isNotEmpty == true ? c.reference! : c.shortId,
                    style: serif(13, color: T.n700),
                  ),
                  if (c.createdAt case final date?)
                    Text(
                      MaterialLocalizations.of(
                        context,
                      ).formatCompactDate(date.toLocal()),
                      style: serif(13, color: T.n700),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              _status(c.status),
            ],
          ),
        ),
      ],
    ),
  );

  Future<void> _pickTopic(FormFieldState<String> field) async {
    final chosen = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (sheet) => ClinicalChoiceSheet(
        title: 'Chọn chủ đề',
        children: [
          for (final topic in _topics)
            ClinicalChoiceRow(
              icon: switch (topic) {
                'Thanh toán' => PhosphorIconsRegular.wallet,
                'Lịch hẹn' => PhosphorIconsRegular.calendar,
                'Bệnh nhân' => PhosphorIconsRegular.user,
                'Đánh giá' => PhosphorIconsRegular.star,
                'Tạm ngưng tài khoản' => PhosphorIconsRegular.lock,
                _ => PhosphorIconsRegular.wrench,
              },
              title: topic,
              selected: field.value == topic,
              onTap: () => Navigator.pop(sheet, topic),
            ),
        ],
      ),
    );
    if (chosen == null || !mounted || !field.mounted) return;
    field.didChange(chosen);
    setState(() => _topic = chosen);
  }

  Widget _compose() => Form(
    key: _form,
    autovalidateMode: AutovalidateMode.onUserInteraction,
    child: gap(14, [
      FormField<String>(
        initialValue: _topic,
        validator: (topic) => topic == null ? 'Chọn chủ đề khiếu nại.' : null,
        builder: (field) => Semantics(
          button: true,
          enabled: !_busy,
          child: Material(
            color: T.shell,
            borderRadius: BorderRadius.circular(12),
            child: InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: _busy ? null : () => _pickTopic(field),
              child: InputDecorator(
                isEmpty: field.value == null,
                decoration: InputDecoration(
                  labelText: 'Chủ đề',
                  floatingLabelBehavior: FloatingLabelBehavior.always,
                  errorText: field.errorText,
                  errorMaxLines: 2,
                  enabled: !_busy,
                  suffixIcon: const ExcludeSemantics(
                    child: Icon(
                      PhosphorIconsRegular.caretDown,
                      size: 16,
                      color: T.n700,
                    ),
                  ),
                ),
                child: Text(
                  field.value ?? 'Chọn chủ đề',
                  style: serif(16, color: field.value == null ? T.n700 : T.ink),
                ),
              ),
            ),
          ),
        ),
      ),
      TextFormField(
        controller: _reason,
        enabled: !_busy,
        minLines: 3,
        maxLines: 6,
        maxLength: _maxChars,
        decoration: const InputDecoration(
          labelText: 'Mô tả',
          hintText: 'Chuyện gì đã xảy ra? Bạn cần hỗ trợ gì?',
          alignLabelWithHint: true,
          helperText: 'Ít nhất 20 ký tự',
          border: OutlineInputBorder(),
        ),
        validator: (value) => (value?.trim().length ?? 0) < _minChars
            ? 'Nhập mô tả ít nhất 20 ký tự.'
            : null,
      ),
      TextFormField(
        controller: _reference,
        enabled: !_busy,
        maxLength: 200,
        decoration: InputDecoration(
          labelText: _topic == 'Thanh toán'
              ? 'Mã giao dịch (nếu có)'
              : 'Mã tham chiếu (nếu có)',
          hintText: _topic == 'Thanh toán' ? null : 'Ví dụ: mã lịch hẹn',
          helperText: _topic == 'Thanh toán'
              ? 'Nếu khiếu nại về giao dịch, gửi kèm mã trong vòng 30 ngày.'
              : null,
          helperMaxLines: 3,
          counterText: '',
          border: const OutlineInputBorder(),
        ),
      ),
      if (_error != null) ErrorNote(_error),
      Btn('Gửi khiếu nại', busy: _busy, onTap: _submit),
    ]),
  );

  @override
  Widget build(BuildContext context) => PScreen(
    bg: T.shell,
    top: PharmTopBar(
      kicker: '',
      title: 'Khiếu nại & hỗ trợ',
      back: true,
      onBack: () => back(context),
    ),
    onRefresh: _refresh,
    body: PharmTabContent(
      child: gap(16, [
        ShellCard(
          color: T.tint,
          child: PharmIllustratedContent(
            art: ClinicalArt.consultation,
            child: Text(
              'Bộ phận hỗ trợ phản hồi trong 2 ngày làm việc.',
              style: serif(15, height: 1.5, weight: FontWeight.w600),
            ),
          ),
        ),
        if (_composing) ...[
          PharmLinkRow(
            icon: PhosphorIconsRegular.x,
            title: 'Đóng biểu mẫu',
            onTap: _busy ? null : () => setState(() => _composing = false),
          ),
          _compose(),
        ] else
          Btn(
            'Tạo khiếu nại',
            icon: PhosphorIconsRegular.plus,
            onTap: () => setState(() => _composing = true),
          ),
        const SectionHead('Khiếu nại của bạn'),
        FutureBuilder<List<Complaint>>(
          future: _complaints,
          builder: (context, snap) {
            if (snap.connectionState == ConnectionState.waiting) {
              return const LinearProgressIndicator(color: T.primary);
            }
            if (snap.hasError || PageConnection.of(context)?.offline == true) {
              return ConnectionRetry(
                message: 'Chưa tải được danh sách khiếu nại.',
                onRetry: _refresh,
              );
            }
            final items = snap.data ?? const <Complaint>[];
            if (items.isEmpty) {
              return ShellCard(
                color: T.ground,
                child: Text(
                  'Bạn chưa gửi khiếu nại nào.',
                  style: serif(14, color: T.n700),
                ),
              );
            }
            return Column(
              children: [
                for (final (i, complaint) in items.indexed) ...[
                  if (i > 0) const Divider(height: 1, color: T.line),
                  _report(complaint),
                ],
              ],
            );
          },
        ),
      ]),
    ),
  );
}
