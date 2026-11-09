// DFOI-353 · Xác minh số điện thoại (S60, và p56 bên dược sĩ) và đổi số (S61).
import 'package:flutter/material.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';
import 'package:pinput/pinput.dart';

import '../../prototype/design.dart';
import 'auth_screens.dart';
import 'auth_service.dart';
import 'resend_cooldown.dart';

export 'auth_service.dart' show PhonePurpose, parsePhoneArg;

// DFOI-353 · Xác minh số điện thoại (S60, và p56 bên dược sĩ). Ba mục đích, một màn.
class PhoneVerifyView extends StatefulWidget {
  final PhonePurpose purpose;
  final String phone; // E.164
  /// Đi tiếp sau khi mã đúng; mỗi app tự điều hướng.
  final void Function(BuildContext context) onVerified;
  const PhoneVerifyView({
    super.key,
    required this.purpose,
    required this.phone,
    required this.onVerified,
  });
  @override
  State<PhoneVerifyView> createState() => _PhoneVerifyViewState();
}

class _PhoneVerifyViewState extends State<PhoneVerifyView>
    with AuthForm, ResendCooldown {
  final _otp = TextEditingController();

  Future<void> _send() => widget.purpose == PhonePurpose.recovery
      ? sendPhoneRecoveryOtp(widget.phone)
      : sendPhoneChangeOtp(widget.phone);

  void _resend() => run(() async {
        await _send();
        toast('Đã gửi lại mã tới ${maskPhone(widget.phone)}.');
        startCooldown();
      });

  void _verify() {
    if (_otp.text.length < 6) {
      return setState(() => error = 'Nhập đủ 6 chữ số.');
    }
    if (!supabaseReady) {
      if (widget.purpose == PhonePurpose.register) {
        signUpDraft.phone = widget.phone;
      }
      widget.onVerified(context);
      return;
    }
    run(() async {
      await (widget.purpose == PhonePurpose.recovery
          ? verifyPhoneRecoveryOtp(widget.phone, _otp.text)
          : verifyPhoneChangeOtp(widget.phone, _otp.text));
      if (widget.purpose == PhonePurpose.register) {
        signUpDraft.phone = widget.phone;
      }
      if (mounted) widget.onVerified(context);
    });
  }

  @override
  void dispose() {
    _otp.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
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
      masthead: const Masthead(
        kicker: 'XÁC MINH SỐ ĐIỆN THOẠI',
        title: 'Nhập mã 6 số',
        back: true,
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Mã đã gửi tới ${maskPhone(widget.phone)} qua SMS, hiệu lực 5 phút.',
            style: serif(14, color: T.n800, height: 1.5),
          ),
          const SizedBox(height: 24),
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
              onCompleted: (_) => _verify(),
            ),
          ),
          const SizedBox(height: 20),
          Center(
            child: GestureDetector(
              onTap: busy || !canResend ? null : _resend,
              child: Text(
                canResend ? 'Gửi lại mã' : 'Gửi lại mã (${cooldown}s)',
                style: serif(
                  13,
                  color: canResend ? T.ink : T.n600,
                  decoration: canResend
                      ? TextDecoration.underline
                      : TextDecoration.none,
                ),
              ),
            ),
          ),
          const SizedBox(height: 28),
          ErrorNote(error),
          submitButton('Xác minh', _verify),
          const SizedBox(height: 20),
          const InkRule(bottom: 12, color: T.n300),
          Row(
            children: [
              PhosphorIcon(
                PhosphorIconsDuotone.shieldCheck,
                size: 18,
                color: T.green,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Mã bảo mật hết hạn sau 5 phút. Không chia sẻ với bất kỳ ai.',
                  style: serif(11.5, color: T.n600, height: 1.45),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Đổi/thêm số xong: bỏ S60 và S61, dừng ở màn đã mở S61.
bool leavesPhoneChange(Route<dynamic> r) =>
    !{'s60', 's61'}.contains(r.settings.name) || r.isFirst;

class S60PhoneVerify extends StatelessWidget {
  const S60PhoneVerify({super.key});
  @override
  Widget build(BuildContext context) {
    final (:purpose, :phone) = parsePhoneArg(routeArg(context));
    return PhoneVerifyView(
      purpose: purpose,
      phone: phone,
      onVerified: (c) {
        switch (purpose) {
          case PhonePurpose.register:
            toast('Xác minh số điện thoại thành công.');
            go(c, 's47'); // AC3
          case PhonePurpose.recovery:
            goReplace(c, 's45', 'reset'); // AC7: phiên khôi phục → đặt mật khẩu mới
          case PhonePurpose.change:
            toast('Đã đổi số điện thoại.');
            // AC8: về màn đã mở S61 (S08 tải lại hồ sơ, hub S31 đọc lại lượt gọi thử — DFOI-375).
            Navigator.of(c).popUntil(leavesPhoneChange);
        }
      },
    );
  }
}

/// S61 · Đổi số điện thoại (AC8). Số cũ còn hiệu lực tới khi số mới được xác minh.
/// Route arg `'add'`: tài khoản chưa có số (S08 "Chưa có", hub S31 mở khoá lượt gọi thử — DFOI-375).
class S61ChangePhone extends StatefulWidget {
  const S61ChangePhone({super.key});
  @override
  State<S61ChangePhone> createState() => _S61ChangePhoneState();
}

class _S61ChangePhoneState extends State<S61ChangePhone> with AuthForm {
  final _phone = TextEditingController();
  @override
  void dispose() {
    _phone.dispose();
    super.dispose();
  }

  void _next() {
    final err = validatePhone(_phone.text);
    if (err != null) return setState(() => error = err);
    final e164 = normalizePhone(_phone.text);
    if (!supabaseReady) return go(context, 's60', 'change:$e164');
    run(() async {
      await sendPhoneChangeOtp(e164);
      if (mounted) go(context, 's60', 'change:$e164');
    });
  }

  @override
  Widget build(BuildContext context) {
    final add = routeArg(context) == 'add';
    return Screen(
      masthead: Masthead(
        kicker: 'TÀI KHOẢN',
        title: add ? 'Thêm số điện thoại' : 'Đổi số điện thoại',
        back: true,
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            add
                ? 'Nhập số điện thoại để nhận mã xác minh 6 số qua SMS.'
                : 'Nhập số điện thoại mới để nhận mã xác minh 6 số qua SMS. Số hiện tại vẫn giữ nguyên cho tới khi bạn xác minh xong.',
            style: serif(14, color: T.n800, height: 1.5),
          ),
          const SizedBox(height: 24),
          LiveField(
            add ? 'Số điện thoại' : 'Số điện thoại mới',
            '0912 345 678',
            controller: _phone,
            keyboard: TextInputType.phone,
          ),
          const SizedBox(height: 24),
          ErrorNote(error),
          submitButton('Gửi mã', _next),
        ],
      ),
    );
  }
}
