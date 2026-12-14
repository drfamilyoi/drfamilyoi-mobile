// The bits of auth with actual branching. Everything else is a call to Supabase.
import 'dart:async';
import 'dart:io' show SocketException;

import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart'
    show AuthException, AuthRetryableFetchException;
import 'package:drfamilyoi_mobile_pharmacist/features/auth/auth_screens.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/auth/auth_service.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/auth/resend_cooldown.dart';

void main() {
  group('authErrorText · mất mạng', () {
    test('timeout 10s đọc ra câu báo lỗi kết nối, không phải văn bản Anh ngữ', () {
      expect(authErrorText(TimeoutException('', const Duration(seconds: 10))),
          contains('Kiểm tra mạng'));
      expect(authErrorText(const SocketException('Failed host lookup')),
          contains('Kiểm tra mạng'));
      // gotrue gói lỗi socket lại thành AuthException: nếu không nhận ra, màn
      // hình sẽ hiện nguyên câu "ClientException with SocketException…".
      expect(
          authErrorText(AuthRetryableFetchException(
              message: 'ClientException with SocketException')),
          contains('Kiểm tra mạng'));
    });

    test('lỗi auth thật vẫn giữ nguyên câu tiếng Việt của nó', () {
      expect(authErrorText(const AuthException('Invalid login credentials')),
          contains('mật khẩu không đúng'));
      expect(authErrorText(const AuthException('Email already registered')),
          contains('đã được đăng ký'));
    });

    test('khoảng cách 60s giữa hai mail đọc ra câu chờ, không phải tiếng Anh', () {
      // Câu thật của GoTrue khi bấm gửi mã lần hai trong vòng 60s.
      expect(
          authErrorText(const AuthException(
              'For security purposes, you can only request this after 42 seconds.')),
          contains('đợi'));
    });

    test('mật khẩu mới trùng mật khẩu cũ có câu tiếng Việt', () {
      // S45 'change-otp' / 'reset' không hỏi mật khẩu cũ, nên chỉ Supabase
      // biết hai cái trùng nhau.
      expect(
          authErrorText(const AuthException(
              'New password should be different from the old password.')),
          'Mật khẩu mới phải khác mật khẩu đang dùng.');
    });
  });

  group('normalizePhone', () {
    test('accepts every shape a Vietnamese user types', () {
      for (final input in [
        '0912345678',
        '912345678',
        '84912345678',
        '+84912345678',
        '+84 912 345 678',
        '0912.345.678',
        '(84) 912-345-678',
      ]) {
        expect(normalizePhone(input), '+84912345678', reason: input);
      }
    });

    test('does not eat a leading 8 that is part of the number', () {
      // 0812345678 is a real prefix; stripping "84" would corrupt it.
      expect(normalizePhone('0812345678'), '+84812345678');
    });
  });

  group('validatePassword', () {
    test('accepts a password meeting all four on-screen rules', () {
      expect(validatePassword('Thuoc2024'), isNull);
    });

    test('rejects each rule violation with its own message', () {
      expect(validatePassword(''), contains('nhập mật khẩu'));
      expect(validatePassword('Ab1'), contains('8 ký tự'));
      expect(validatePassword('thuoc2024'), contains('chữ hoa'));
      expect(validatePassword('ThuocThuoc'), contains('chữ số'));
    });

    test('the rule helpers agree with the validator', () {
      const good = 'Thuoc2024';
      expect(
        hasMinLength(good) && hasBothCases(good) && hasDigit(good),
        isTrue,
      );
      expect(hasDigit('ThuocThuoc'), isFalse);
      expect(hasBothCases('thuoc2024'), isFalse);
    });
  });

  group('validateEmail', () {
    test('accepts ordinary addresses', () {
      for (final e in [
        'a@b.co',
        'ban.lan+rx@drfamilyoi.com',
        'x@sub.domain.vn',
      ]) {
        expect(validateEmail(e), isNull, reason: e);
      }
    });

    test('distinguishes an empty address from a malformed address', () {
      expect(validateEmail(''), 'Vui lòng nhập email.');
      for (final e in ['nope', 'a@b', 'a@@b.co', '@b.co']) {
        expect(validateEmail(e), 'Email không hợp lệ.', reason: e);
      }
    });
  });

  test('Google sign-in refuses to open a picker it cannot finish', () async {
    // GOOGLE_WEB_CLIENT_ID is unset here, as it is in any build that forgot
    // --dart-define-from-file. Without it Google returns a token Supabase
    // rejects, so fail loudly before the account sheet appears.
    expect(signInWithGoogle(), throwsA(isA<AuthException>()));
  });

  group('sign-up completion flag', () {
    test('Google metadata alone is not a finished account', () {
      // What GoTrue writes on a first Google sign-in. Reading full_name as the
      // flag is what let Google skip S46/S47.
      expect(
        signUpCompleted({'full_name': 'Nguyễn Thị Lan', 'name': 'Lan', 'email_verified': true}),
        isFalse,
      );
      expect(signUpCompleted(null), isFalse);
      expect(signUpCompleted({'terms_accepted_at': ' '}), isFalse);
    });

    test('only the terms step marks it finished', () {
      expect(signUpCompleted({'terms_accepted_at': '2026-09-24T03:00:00Z'}), isTrue);
    });
  });

  group('Google profile photo', () {
    const googlePhoto = 'https://lh3.googleusercontent.com/avatar';

    test('is adopted when the app profile has no avatar', () {
      expect(googleAvatarToAdopt(null, googlePhoto), googlePhoto);
      expect(googleAvatarToAdopt('  ', googlePhoto), googlePhoto);
    });

    test('never overwrites an avatar selected inside the app', () {
      expect(
        googleAvatarToAdopt('https://storage.example/custom.jpg', googlePhoto),
        isNull,
      );
    });

    test('ignores a missing Google photo', () {
      expect(googleAvatarToAdopt(null, null), isNull);
      expect(googleAvatarToAdopt(null, '  '), isNull);
    });
  });

  test('signUpDraft.clear wipes the password after account creation', () {
    signUpDraft
      ..email = 'a@b.co'
      ..password = 'Thuoc2024'
      ..fullName = 'Lan'
      ..acceptedTerms = true;
    signUpDraft.clear();
    expect(signUpDraft.password, isEmpty);
    expect(signUpDraft.email, isEmpty);
    expect(signUpDraft.acceptedTerms, isFalse);
  });

  group('resendWaitSeconds', () {
    test('đọc số giây từ câu giới hạn 60s của GoTrue', () {
      expect(
          resendWaitSeconds(
              'For security purposes, you can only request this after 42 seconds.'),
          42);
      expect(
          resendWaitSeconds(
              'For security purposes, you can only request this after 1 second.'),
          1);
    });

    test('câu giới hạn không kèm số thì chờ đủ 60s', () {
      expect(resendWaitSeconds('For security purposes, try again later.'), 60);
    });

    test('lỗi khác không phải "mã trước vẫn dùng được"', () {
      // Giới hạn giờ của cả project và sai mã phải hiện ra như lỗi thật.
      expect(resendWaitSeconds('Email rate limit exceeded'), isNull);
      expect(resendWaitSeconds('Token has expired or is invalid'), isNull);
      expect(resendWaitSeconds(''), isNull);
    });
  });

  group('parseOtpArg', () {
    test('tells the sign-up code apart from the recovery code', () {
      // Wrong branch here means S03 calls verifyOTP with the wrong OtpType and
      // every correct code the user types comes back "invalid".
      expect(parseOtpArg('signup:lan@drfamilyoi.com'),
          (purpose: OtpPurpose.signup, email: 'lan@drfamilyoi.com'));
      expect(parseOtpArg('recovery:lan@drfamilyoi.com'),
          (purpose: OtpPurpose.recovery, email: 'lan@drfamilyoi.com'));
    });

    test('change is its own purpose, so S03 returns to S45 not S14', () {
      // Same recovery code as UC-07, but the next screen is S45 'change-otp'
      // (stay signed in, back to S53) instead of S45 'reset' (goHome).
      expect(parseOtpArg('change:lan@drfamilyoi.com'),
          (purpose: OtpPurpose.change, email: 'lan@drfamilyoi.com'));
    });

    test('a bare address or unknown purpose stays the recovery flow', () {
      expect(parseOtpArg('lan@drfamilyoi.com'),
          (purpose: OtpPurpose.recovery, email: 'lan@drfamilyoi.com'));
      expect(parseOtpArg(null), (purpose: OtpPurpose.recovery, email: ''));
      expect(parseOtpArg('whatever:lan@drfamilyoi.com'),
          (purpose: OtpPurpose.recovery, email: 'lan@drfamilyoi.com'));
    });
  });
}
