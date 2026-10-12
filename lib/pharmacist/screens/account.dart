// Group K — account, auth & compliance.
// Not in the design handoff: these close the shared use cases the UC document
// assigns to the Pharmacist actor (03 terms, 04 OTP, 06 Google sign-in,
// 07 reset password, 08 change password, 10 delete account, 11 data export,
// 12 unlink Google, 50 complaints).
//
// Mật khẩu và danh tính do Supabase Auth giữ — app không bao giờ tự băm mật
// khẩu hay tự sinh JWT.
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
          kicker: 'Reset password · UC-09',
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
              hint: 'khoa.tran@anduoc.vn',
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
          kicker: pharmSignupFlow ? 'Đăng ký · bước 2/5' : 'Verify OTP · UC-06',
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
              'Không ai từ An Dược hỏi mã này qua điện thoại hay tin nhắn. Nếu có, hãy báo trong Hỗ trợ.'),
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
        kicker: pharmSignupFlow ? 'Đăng ký · bước 3/5' : 'New password · UC-09',
        title: pharmSignupFlow ? 'Đặt mật khẩu' : 'Đặt mật khẩu mới',
        back: true,
        onBack: () => back(context),
      ),
      padding: const EdgeInsets.all(T.pageH),
      body: gap(17, [
        Field.input('Mật khẩu mới',
            controller: _password,
            hint: '••••••••••••',
            obscure: true,
            onChanged: (_) => setState(() => _reused = false),
            size: 17),
        Field.input('Nhập lại mật khẩu mới',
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
          kicker: 'Change password · UC-10',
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

  static const version = 'v2.1';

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

  @override
  Widget build(BuildContext context) => PScreen(
        top: PharmTopBar(
          kicker: pharmSignupFlow ? 'Đăng ký · bước 5/5' : 'Privacy · UC-05',
          title: 'Điều khoản & quyền riêng tư',
          back: true,
          onBack: () => back(context),
          trailing: P41Terms.version,
        ),
        body: gap(15, [
          body(
              'Bản ${P41Terms.version} là bản đang có hiệu lực. Bản mới có hiệu lực sau 30 ngày kể từ khi thông báo.'),
          Column(
            children: [
              const SectionHead('Bạn đồng ý những gì'),
              _Clause('Xử lý dữ liệu y tế của bệnh nhân',
                  'Chỉ trong phạm vi phiên tư vấn đang diễn ra. Quyền xem EMR bị thu hồi ngay khi phiên kết thúc và mọi lần mở đều ghi nhật ký.'),
              _Clause('Lưu trữ nội dung tư vấn',
                  'Tin nhắn, ghi chú SOAP và lời khuyên được lưu tối thiểu 5 năm theo quy định hồ sơ hành nghề.'),
              _Clause('Ghi hình cuộc gọi video',
                  'Cuộc gọi được ghi và cả hai bên đều thấy chỉ báo "Đang ghi hình" trong suốt cuộc gọi.'),
              _Clause('Trách nhiệm chuyên môn',
                  'Bạn tư vấn trong phạm vi hành nghề dược. Ca cần chẩn đoán phải chuyển sang bác sĩ.'),
              _Clause('Thù lao & hợp đồng cộng tác',
                  'Thù lao tính 30.000 đ cho mỗi phiên tư vấn có cuộc gọi thoại/video kết nối từ 1 phút. Admin chuyển khoản thủ công trước ngày 05 hằng tháng cho tháng liền trước.'),
              _Clause('Giấy tờ hành nghề',
                  'CCHN, CCCD và ảnh mã QR nhận tiền lưu ở bucket riêng tư, chỉ Admin thẩm định xem được (BR-13).'),
            ],
          ),
          const Panel.neutral(
              'Rút lại chấp thuận đồng nghĩa với việc ngừng nhận tư vấn. Lịch sử phiên và các kỳ thanh toán vẫn xem được.',
              icon: PhosphorIconsDuotone.info),
        ]),
        footer: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ErrorNote(_error),
            Btn(pharmSignupFlow ? 'Đồng ý & tạo tài khoản' : 'Tôi đã đọc và đồng ý',
                busy: _busy, onTap: _accept),
            const SizedBox(height: 9),
            Btn('Tải bản PDF',
                bg: Colors.transparent,
                fg: T.ink,
                border: T.ink,
                pad: 12,
                size: 13,
                caps: true,
                icon: PhosphorIconsDuotone.arrowSquareOut,
                onTap: () => notify(
                    context, 'Bản PDF sẽ được gửi tới email hành nghề của bạn.')),
          ],
        ),
      );
}

class _Clause extends StatelessWidget {
  final String title;
  final String text;
  const _Clause(this.title, this.text);
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(vertical: 12),
        decoration:
            const BoxDecoration(border: Border(bottom: BorderSide(color: T.n300))),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const PhosphorIcon(PhosphorIconsDuotone.checkCircle, size: 18, color: T.primary),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: serif(14.5, weight: FontWeight.w600)),
                  const SizedBox(height: 3),
                  Text(text, style: serif(12, height: 1.5, color: T.n700)),
                ],
              ),
            ),
          ],
        ),
      );
}

/// 42 · Dữ liệu & tài khoản — unlink Google, data export, account deletion
/// (UC 12, 11, 10 — BR-09 keeps a reversible waiting period).
class P42DataAccount extends StatefulWidget {
  const P42DataAccount({super.key});
  @override
  State<P42DataAccount> createState() => _P42DataAccountState();
}

class _P42DataAccountState extends State<P42DataAccount> {
  List<UserIdentity> _identities = const [];
  List<AccountRequest> _requests = const [];
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final identities = await Auth.identities();
      final requests = await PharmacistRepo.accountRequests();
      if (!mounted) return;
      setState(() {
        _identities = identities;
        _requests = requests;
      });
    } on PharmError catch (e) {
      if (mounted) notify(context, e.message, bad: true);
    }
  }

  AccountRequest? _request(String kind) =>
      _requests.where((r) => r.kind == kind).firstOrNull;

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
    await _run(() => Auth.unlink(identity), 'Đã gỡ liên kết.');
  }

  @override
  Widget build(BuildContext context) {
    final google =
        _identities.where((i) => i.provider == 'google').firstOrNull;
    final exportRequest = _request('EXPORT');
    final deleteRequest = _request('DELETE');

    return PScreen(
      top: PharmTopBar(
        kicker: 'Account & data · UC-11/12/21',
        title: 'Dữ liệu & tài khoản',
        back: true,
        onBack: () => back(context),
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SectionHead('Đăng nhập liên kết'),
          Container(
            padding: const EdgeInsets.symmetric(vertical: 13),
            decoration: const BoxDecoration(
                border: Border(bottom: BorderSide(color: T.n300))),
            child: Row(
              children: [
                const PhosphorIcon(PhosphorIconsDuotone.googleLogo,
                    size: 22, color: T.primary),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                          google == null
                              ? 'Google · chưa liên kết'
                              : 'Google · ${google.identityData?['email'] ?? currentSession.value.email}',
                          style: serif(14.5, weight: FontWeight.w600)),
                      const SizedBox(height: 2),
                      Text(
                          google == null
                              ? 'Đăng nhập bằng Google để liên kết tài khoản'
                              : 'Đang dùng để đăng nhập',
                          style: serif(11.5, color: T.n700)),
                    ],
                  ),
                ),
                if (google != null)
                  LinkBtn('Gỡ liên kết',
                      color: T.red, size: 12, onTap: () => _unlink(google)),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
                'Gỡ liên kết yêu cầu bạn đặt mật khẩu thường trước, để không mất quyền truy cập tài khoản.',
                style: serif(11.5, height: 1.5, color: T.n700)),
          ),
          const SizedBox(height: 10),
          Btn.outline('Đổi mật khẩu',
              pad: 11, onTap: () => go(context, 'p40')),
          const SectionHead('Dữ liệu cá nhân', top: 18),
          Container(
            padding: const EdgeInsets.symmetric(vertical: 13),
            decoration: const BoxDecoration(
                border: Border(bottom: BorderSide(color: T.n300))),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Yêu cầu bản sao dữ liệu',
                          style: serif(14.5, weight: FontWeight.w600)),
                      const SizedBox(height: 2),
                      Text(
                          'Hồ sơ, ca tư vấn, ghi chú, các kỳ thanh toán và nhật ký truy cập — gửi qua email trong 48 giờ.',
                          style: serif(11.5, height: 1.5, color: T.n700)),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                exportRequest == null
                    ? const Pill.neutral('Chưa yêu cầu')
                    : const Pill('Đang xử lý'),
              ],
            ),
          ),
          const SizedBox(height: 14),
          Btn.outline('Yêu cầu xuất dữ liệu',
              icon: PhosphorIconsDuotone.uploadSimple,
              busy: _busy,
              enabled: exportRequest == null,
              onTap: () => _run(
                  () => PharmacistRepo.requestAccountAction('EXPORT'),
                  'Đã ghi nhận yêu cầu xuất dữ liệu.')),
          const SectionHead('Xoá tài khoản', color: T.red, top: 18),
          const SizedBox(height: 12),
          // BR-09 · 30 ngày chờ, huỷ được trong thời gian đó.
          if (deleteRequest != null)
            Panel.alert(
                'Yêu cầu xoá đang chờ. Tài khoản sẽ bị xoá vào '
                '${_date(deleteRequest.effectiveAt)}. Bạn có thể huỷ trước thời điểm đó.')
          else
            const Panel.alert(
                'Yêu cầu xoá có 30 ngày chờ. Trong thời gian đó bạn có thể huỷ. Sau đó hồ sơ bị xoá, nhưng ghi chú tư vấn đã ký vẫn được lưu ẩn danh theo quy định hồ sơ y tế.'),
          const SizedBox(height: 12),
          Text(
              'Không thể gửi yêu cầu khi còn ca đang mở hoặc còn kỳ thanh toán chưa được chi trả.',
              style: serif(11.5, height: 1.5, color: T.n700)),
          const SizedBox(height: 14),
          if (deleteRequest != null)
            Btn('Huỷ yêu cầu xoá',
                pad: 12,
                size: 13,
                caps: true,
                busy: _busy,
                onTap: () => _run(
                    () => PharmacistRepo.cancelAccountRequest(deleteRequest.id),
                    'Đã huỷ yêu cầu xoá tài khoản.'))
          else
            Btn('Yêu cầu xoá tài khoản',
                bg: Colors.transparent,
                fg: T.red,
                border: T.red,
                pad: 12,
                size: 13,
                caps: true,
                busy: _busy,
                onTap: () => _confirmDelete(context)),
        ],
      ),
    );
  }

  void _confirmDelete(BuildContext context) {
    showDialog<void>(
      context: context,
      builder: (dialog) => AlertDialog(
        backgroundColor: T.ground,
        shape: const RoundedRectangleBorder(),
        title: Text('Xoá tài khoản?',
            style: serif(19, weight: FontWeight.w600)),
        content: Text(
            'Yêu cầu có 30 ngày chờ. Trong thời gian đó bạn vẫn đăng nhập và huỷ được.',
            style: serif(13.5, height: 1.5, color: T.n800)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog),
            child: Text('Ở lại', style: serif(13.5, color: T.n700)),
          ),
          TextButton(
            onPressed: () {
              Navigator.pop(dialog);
              _run(() => PharmacistRepo.requestAccountAction('DELETE'),
                  'Đã gửi yêu cầu xoá. Bạn có 30 ngày để đổi ý.');
            },
            child: Text('Gửi yêu cầu',
                style: serif(13.5, weight: FontWeight.w600, color: T.red)),
          ),
        ],
      ),
    );
  }

  static String _date(DateTime? at) {
    if (at == null) return 'sau 30 ngày';
    final d = at.toLocal();
    return '${d.day.toString().padLeft(2, '0')}.'
        '${d.month.toString().padLeft(2, '0')}.${d.year}';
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
  static const _maxChars = 1000;

  final _reference = TextEditingController();
  final _reason = TextEditingController();
  String _topic = _topics.first;
  late Future<List<Complaint>> _complaints;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _complaints = PharmacistRepo.complaints();
  }

  @override
  void dispose() {
    _reference.dispose();
    _reason.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await PharmacistRepo.fileComplaint(
          topic: _topic,
          reason: _reason.text,
          reference: _reference.text.trim().isEmpty ? null : _reference.text);
      if (!mounted) return;
      notify(context, 'Đã gửi khiếu nại. Admin phản hồi trong 2 ngày làm việc.');
      _reason.clear();
      _reference.clear();
      setState(() => _complaints = PharmacistRepo.complaints());
    } on PharmError catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  static Pill _status(String status) => switch (status) {
        'RESOLVED' => const Pill('Đã giải quyết'),
        'CLOSED' => const Pill.neutral('Đã đóng'),
        'IN_PROGRESS' => const Pill.alert('Đang xử lý'),
        _ => const Pill.alert('Đang chờ'),
      };

  Widget _report(Complaint c) => Container(
        padding: const EdgeInsets.symmetric(vertical: 12),
        decoration:
            const BoxDecoration(border: Border(bottom: BorderSide(color: T.n300))),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(c.topic,
                      style: serif(14.5, weight: FontWeight.w600)),
                  const SizedBox(height: 2),
                  Text('${c.reference?.isNotEmpty == true ? c.reference! : c.shortId} · ${_short(c.createdAt)}',
                      style: serif(11.5, color: T.n700)),
                ],
              ),
            ),
            const SizedBox(width: 10),
            _status(c.status),
          ],
        ),
      );

  @override
  Widget build(BuildContext context) => PScreen(
        top: PharmTopBar(
          kicker: 'Support · UC-68',
          title: 'Khiếu nại & hỗ trợ',
          back: true,
          onBack: () => back(context),
        ),
        body: gap(15, [
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              microLabel('Loại khiếu nại', size: 9.5, track: 0.16),
              const SizedBox(height: 8),
              chips([
                for (final t in _topics)
                  Chip2(t,
                      selected: _topic == t,
                      size: 12,
                      onTap: () => setState(() => _topic = t)),
              ]),
            ],
          ),
          Field.input('Mã tham chiếu (không bắt buộc)',
              controller: _reference, hint: 'Ví dụ: kỳ 07.2026 hoặc ca #2611'),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              microLabel('Mô tả', size: 9.5, track: 0.16),
              const SizedBox(height: 7),
              Container(
                width: double.infinity,
                constraints: const BoxConstraints(minHeight: 96),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(border: Border.all(color: T.ink)),
                child: TextField(
                  controller: _reason,
                  maxLines: null,
                  minLines: 3,
                  maxLength: _maxChars,
                  onChanged: (_) => setState(() {}),
                  style: serif(14, height: 1.55),
                  cursorColor: T.primary,
                  cursorWidth: 1.5,
                  decoration: InputDecoration(
                    isDense: true,
                    border: InputBorder.none,
                    counterText: '',
                    contentPadding: EdgeInsets.zero,
                    hintText: 'Mô tả càng cụ thể càng xử lý nhanh…',
                    hintStyle: serif(14, height: 1.55, color: T.n500),
                  ),
                ),
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  const Expanded(child: SizedBox.shrink()),
                  Text('${_reason.text.length} / $_maxChars',
                      style: serif(11,
                          color: _reason.text.length < 20 ? T.n700 : T.primary)),
                ],
              ),
            ],
          ),
          Column(
            children: [
              const SectionHead('Khiếu nại của bạn'),
              FutureBuilder<List<Complaint>>(
                future: _complaints,
                builder: (context, snap) {
                  final items = snap.data ?? const <Complaint>[];
                  if (snap.connectionState == ConnectionState.waiting) {
                    return const Padding(
                      padding: EdgeInsets.symmetric(vertical: 20),
                      child: Center(
                          child: SizedBox(
                              width: 18,
                              height: 18,
                              child:
                                  CircularProgressIndicator(strokeWidth: 1.8))),
                    );
                  }
                  if (snap.hasError) {
                    final e = snap.error;
                    return Padding(
                      padding: const EdgeInsets.symmetric(vertical: 18),
                      child: Text(e is PharmError ? e.message : 'Không tải được danh sách khiếu nại.',
                          style: serif(13, color: T.red)),
                    );
                  }
                  if (items.isEmpty) {
                    return Padding(
                      padding: const EdgeInsets.symmetric(vertical: 18),
                      child: Text('Bạn chưa gửi khiếu nại nào.',
                          style: serif(13, color: T.n700)),
                    );
                  }
                  return Column(children: [for (final c in items) _report(c)]);
                },
              ),
            ],
          ),
          footnote(
              'Admin phản hồi trong 2 ngày làm việc. Khiếu nại về giao dịch phải gửi trong 30 ngày kèm mã giao dịch.'),
        ]),
        footer: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ErrorNote(_error),
            Btn('Gửi khiếu nại',
                busy: _busy,
                enabled: _reason.text.trim().length >= 20,
                onTap: _submit),
          ],
        ),
      );

  static String _short(DateTime? at) {
    if (at == null) return '—';
    final d = at.toLocal();
    return '${d.day.toString().padLeft(2, '0')}.${d.month.toString().padLeft(2, '0')}';
  }
}
