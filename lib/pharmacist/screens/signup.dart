// Group L — hai bước đăng ký mà app dược sĩ chưa có.
//
// Thứ tự khớp app người dùng: email (p50) → OTP (p38) → mật khẩu (p39) →
// hồ sơ (p51) → điều khoản (p41) → rồi mới tới hồ sơ hành nghề (p03).
// Tài khoản ra đời ở bước OTP, không phải ở bước cuối — không bao giờ tồn tại
// tài khoản gắn với một email chưa chứng minh được quyền sở hữu.
//
// Toàn bộ logic gọi features/auth/auth_service.dart của app người dùng. Đây
// chỉ là vỏ giao diện theo phong cách dược sĩ: một luật OTP, một bản cài đặt.
import '../../core/widgets/date_wheel.dart';
import 'package:flutter/material.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';

import '../../features/auth/auth_service.dart' as auth;
import '../../mode_switch.dart' show pharmacistModePending, returnToSignIn;
import '../data/rules.dart';
import '../data/session.dart';
import '../design.dart';

/// 50 · Email hành nghề — bước 1/5 của đăng ký dược sĩ.
class P50SignupEmail extends StatefulWidget {
  const P50SignupEmail({super.key});
  @override
  State<P50SignupEmail> createState() => _P50SignupEmailState();
}

class _P50SignupEmailState extends State<P50SignupEmail> {
  final _email = TextEditingController(text: auth.signUpDraft.email);
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _email.dispose();
    super.dispose();
  }

  Future<void> _next() async {
    final email = normalizeEmail(_email.text);
    auth.signUpDraft.email = email;
    pharmSignupFlow = true;

    if (!auth.supabaseReady) return go(context, 'p38');

    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      // signInWithOtp() không bao giờ báo "already registered" — nó nhận cả
      // email đã có tài khoản và lặng lẽ đăng nhập người đó ở bước sau. Hỏi
      // trước (migrations/011, 012) thì mới nói được câu đúng.
      if (await auth.emailTaken(email)) {
        if (mounted) {
          setState(() =>
              _error = 'Email này đã có tài khoản. Hãy đăng nhập rồi nộp hồ sơ hành nghề.');
        }
        return;
      }
      await auth.sendSignUpOtp(email);
      if (!mounted) return;
      notify(context, 'Đã gửi mã xác thực tới $email.');
      go(context, 'p38');
    } catch (_) {
      if (mounted) {
        setState(() =>
            _error = 'Không gửi được mã. Kiểm tra kết nối rồi thử lại.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => PScreen(
        top: PharmTopBar(
          kicker: 'Đăng ký · bước 1/5',
          title: 'Email hành nghề',
          back: true,
          onBack: () {
            pharmSignupFlow = false;
            back(context);
          },
        ),
        padding: const EdgeInsets.all(T.pageH),
        // The send button sits right under the field (Fu 16/11) instead of
        // being pinned to the bottom with a screen-high gap above it.
        body: gap(17, [
          body('Chúng tôi sẽ gửi mã 6 số tới email này để xác thực.'),
          Field.input('Email hành nghề',
              controller: _email,
              required: true,
              hint: 'ban@email.com',
              keyboardType: TextInputType.emailAddress,
              onChanged: (_) => setState(() {}),
              size: 17),
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ErrorNote(_error),
              Btn('Gửi mã xác thực',
                  busy: _busy, enabled: isValidEmail(_email.text), onTap: _next),
              const SizedBox(height: 9),
              // Không có màn đăng nhập riêng cho dược sĩ: S02 là cổng chung,
              // đăng nhập xong goHome() mở lại chế độ dược sĩ ở đúng bước theo
              // trạng thái hồ sơ (p03 nếu chưa nộp).
              Center(
                child: LinkBtn('Đã có tài khoản? Đăng nhập',
                    size: 15,
                    onTap: () {
                      pharmSignupFlow = false;
                      pharmacistModePending = true;
                      returnToSignIn();
                    }),
              ),
            ],
          ),
          const Panel(
            'Sau khi có tài khoản, bạn hoàn tất hồ sơ hành nghề: thông tin '
            'CCHN, giấy tờ và thông tin nhận tiền. Quản trị viên sẽ thẩm định trước khi duyệt.',
            icon: PhosphorIconsDuotone.identificationCard,
            iconColor: T.primary,
          ),
        ]),
      );
}

/// 51 · Hồ sơ cá nhân — bước 4/5. Tên thật, để đối chiếu với tên trên CCHN
/// ở bước nộp hồ sơ (BR-14).
class P51SignupProfile extends StatefulWidget {
  const P51SignupProfile({super.key});
  @override
  State<P51SignupProfile> createState() => _P51SignupProfileState();
}

class _P51SignupProfileState extends State<P51SignupProfile> {
  final _name = TextEditingController(text: auth.signUpDraft.fullName);
  final _phone = TextEditingController(
      text: auth.signUpDraft.phone.isEmpty ? '' : auth.signUpDraft.phone);
  final _dob = TextEditingController();
  DateTime? _birthday;
  int _gender = 0;
  bool _busy = false;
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

  Future<void> _next() async {
    auth.signUpDraft
      ..fullName = normalizeName(_name.text)
      ..gender = _genderCodes[_gender]
      ..dateOfBirth = _birthday == null
          ? null
          : '${_birthday!.year}-${_birthday!.month.toString().padLeft(2, '0')}'
              '-${_birthday!.day.toString().padLeft(2, '0')}';
    final perr = auth.validatePhone(_phone.text);
    if (perr != null) {
      setState(() => _phoneError = perr);
      return;
    }
    setState(() => _phoneError = null);
    final e164 = auth.normalizePhone(_phone.text);
    if (auth.signUpDraft.phone == e164) {
      go(context, 'p41');
      return;
    }
    if (!auth.supabaseReady) {
      auth.signUpDraft.phone = e164;
      go(context, 'p41');
      return;
    }
    setState(() => _busy = true);
    try {
      await auth.sendPhoneChangeOtp(e164);
      if (mounted) go(context, 'p56', 'register:$e164');
    } catch (e) {
      if (mounted) notify(context, auth.authErrorText(e), bad: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => PScreen(
        top: PharmTopBar(
          kicker: 'Đăng ký · bước 4/5',
          title: 'Hồ sơ cá nhân',
          back: true,
          onBack: () => back(context),
        ),
        padding: const EdgeInsets.all(T.pageH),
        body: gap(17, [
          body('Ghi đúng họ tên như trên Chứng chỉ hành nghề. Tên chủ tài khoản '
              'nhận tiền phải trùng tên này.'),
          const RequiredLegend(),
          Field.input('Họ và tên',
              controller: _name,
              required: true,
              hint: 'Trần Minh Khoa',
              onChanged: (_) => setState(() {}),
              size: 17),
          Field.input('Số điện thoại',
              controller: _phone,
              required: true,
              hint: '0912 345 678',
              keyboardType: TextInputType.phone,
              error: _phoneError,
              onChanged: (_) => setState(() {}),
              size: 17),
          // `readOnly` chặn bàn phím, nhưng TextField vẫn nuốt cú chạm nên
          // GestureDetector không bao giờ nhận được: AbsorbPointer nhường chạm cho nó.
          GestureDetector(
            onTap: _pickBirthday,
            behavior: HitTestBehavior.opaque,
            child: AbsorbPointer(
              child: Field.input('Ngày sinh',
                  controller: _dob,
                  hint: 'dd/mm/yyyy',
                  readOnly: true,
                  size: 17),
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const FieldLabel('Giới tính', required: true),
              const SizedBox(height: 8),
              chips([
                for (var i = 0; i < _genders.length; i++)
                  Chip2(_genders[i],
                      selected: _gender == i,
                      onTap: () => setState(() => _gender = i)),
              ]),
            ],
          ),
        ]),
        footer: Btn('Tiếp tục',
            busy: _busy,
            enabled: normalizeName(_name.text).isNotEmpty,
            onTap: _next),
      );
}
