// Supabase Auth — the whole auth surface for the app.
//
// Firebase stays in this project for FCM only; every identity and every row
// lives in Supabase Postgres. See migrations/001_auth.sql for the auth.users →
// public.users link and the RLS policies that make this safe to ship.
import 'dart:async';
import 'dart:io' show SocketException;

import 'package:google_sign_in/google_sign_in.dart';
import 'package:http/http.dart' show ClientException;
import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'push_notification_service.dart';

/// Set by main.dart. False when the app runs without --dart-define credentials,
/// which is how the 55-screen prototype still tap-throughs standalone.
bool supabaseReady = false;

/// Paste the Google OAuth *Web application client ID* into
/// GOOGLE_WEB_CLIENT_ID in env.json (copied from env.json.example). Android
/// also needs its registered OAuth client and android/app/google-services.json,
/// but neither the Android client ID nor the Web client secret belongs here.
const _googleWebClientId = String.fromEnvironment('GOOGLE_WEB_CLIENT_ID');

SupabaseClient get _db => Supabase.instance.client;

User? get currentUser => supabaseReady ? _db.auth.currentUser : null;
bool get isSignedIn => currentUser != null;

// ---------------------------------------------------------------------------
// Email + password.

Future<void> signIn(String email, String password) async {
  await _db.auth.signInWithPassword(email: email.trim(), password: password);
  await registerPushToken();
}

/// Google is signed out too, or the plugin keeps the cached account and the
/// next "Tiếp tục với Google" silently signs the same person back in with no
/// picker — so nobody can switch accounts and sign-out doesn't look like one.
/// The push token goes first, while the session can still write the row.
Future<void> signOut() async {
  await unregisterPushToken();
  await GoogleSignIn().signOut();
  await _db.auth.signOut();
}

Future<void> sendPasswordReset(String email) =>
    _db.auth.resetPasswordForEmail(email.trim());

/// UC-08. Supabase has no "verify old password" call, so we re-authenticate
/// with it first — otherwise a stolen unlocked phone can change the password.
Future<void> changePassword(String current, String next) async {
  final email = currentUser?.email;
  if (email == null) throw const AuthException('Chưa đăng nhập.');
  await _db.auth.signInWithPassword(email: email, password: current);
  await updatePassword(next);
}

/// UC-07 step 2. Supabase emails a 6-digit recovery token; verifying it opens a
/// short-lived session, which is what lets updatePassword() below succeed.
/// Requires the "Reset Password" email template to contain {{ .Token }} —
/// the stock template only has the magic link. See docs/email-recovery.html.
Future<void> verifyRecoveryOtp(String email, String token) async {
  await _db.auth.verifyOTP(
    email: email.trim(),
    token: token,
    type: OtpType.recovery,
  );
}

/// Used where a session is already active: the recovery session from
/// verifyRecoveryOtp(), or S45 'change-otp' after the same code stood in for
/// the current password.
///
/// This device keeps its session; every other device is signed out, same as
/// pharmacist mode (`Auth.setNewPassword` in pharmacist/data/session.dart;
/// DFOI-190 AC6, DFOI-274). Supabase Auth already deletes the other sessions on a password change — the
/// explicit call just keeps both halves of the app saying the same thing.
/// `others` emits no signedOut here, so listenForSignOut() stays quiet.
Future<void> updatePassword(String next) async {
  await _db.auth.updateUser(UserAttributes(password: next));
  // Best effort, never throws: the new password is already live, and failing
  // here would tell the user a successful change failed.
  try {
    await _db.auth.signOut(scope: SignOutScope.others);
  } catch (e) {
    debugPrint('Không đăng xuất được các máy khác sau khi đổi mật khẩu ($e)');
  }
}

/// UC-07 last step. The recovery session verifyRecoveryOtp() opened is a real
/// sign-in, so the user stays in (S45's button says "Đặt lại & đăng nhập") —
/// which means this device also needs its push token, like signIn() does.
Future<void> resetPassword(String next) async {
  await updatePassword(next);
  await registerPushToken();
}

// ---------------------------------------------------------------------------
// Google. google_sign_in 6.x API — the current Supabase docs show the 7.x
// `initialize()` flow, which this pinned version does not have.

Future<bool> signInWithGoogle() async {
  if (_googleWebClientId.isEmpty) {
    throw const AuthException('Chưa cấu hình GOOGLE_WEB_CLIENT_ID.');
  }
  final google = GoogleSignIn(serverClientId: _googleWebClientId);
  final account = await google.signIn();
  if (account == null) return false; // user backed out of the sheet
  final tokens = await account.authentication;
  final idToken = tokens.idToken;
  if (idToken == null) {
    throw const AuthException('Google không trả về idToken.');
  }
  await _db.auth.signInWithIdToken(
    provider: OAuthProvider.google,
    idToken: idToken,
    accessToken: tokens.accessToken,
  );
  try {
    await _adoptGoogleAvatarWhenMissing(account.photoUrl);
  } catch (e) {
    // Authentication succeeded already. A transient profile-photo sync failure
    // must not turn a valid Google login into a login error.
    debugPrint('Google avatar sync skipped: $e');
  }
  await registerPushToken();
  return true;
}

/// Copies the Google account photo into the app profile only when the user has
/// never chosen an avatar here. A later Google login must not overwrite a
/// photo the user deliberately cropped and uploaded in DFOI-36.
Future<void> _adoptGoogleAvatarWhenMissing(String? googlePhotoUrl) async {
  final uid = currentUser?.id;
  if (uid == null) return;
  final row = await _db
      .from('users')
      .select('avatar_url')
      .eq('id', uid)
      .maybeSingle();
  if (row == null) return;

  final avatar = googleAvatarToAdopt(
    row['avatar_url']?.toString(),
    googlePhotoUrl,
  );
  if (avatar == null) return;
  await _db
      .from('users')
      .update({
        'avatar_url': avatar,
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      })
      .eq('id', uid);
}

/// Pure decision used by the Google-login sync and its unit tests.
String? googleAvatarToAdopt(String? existingAvatar, String? googlePhotoUrl) {
  if ((existingAvatar ?? '').trim().isNotEmpty) return null;
  final candidate = (googlePhotoUrl ?? '').trim();
  return candidate.isEmpty ? null : candidate;
}

// ---------------------------------------------------------------------------
// Sign-up. Five screens: email → OTP → password → profile → terms. The auth
// user is born at OTP (email proven before anything is stored); the draft
// outlives the screens and lands on the final "Tạo tài khoản" tap.

class SignUpDraft {
  String email = '';
  String password = '';
  String fullName = '';
  String phone = '';
  String? dateOfBirth; // ISO yyyy-MM-dd
  String? gender;
  bool acceptedTerms = false;
  bool acceptedHealthData = false;
  bool acceptedMarketing = false;

  void clear() {
    email = password = fullName = phone = '';
    dateOfBirth = gender = null;
    acceptedTerms = acceptedHealthData = acceptedMarketing = false;
  }
}

/// ponytail: a module-level draft is the whole state layer for a linear wizard
/// you can only walk forwards. Promote to a provider if the flow ever branches.
final signUpDraft = SignUpDraft();

/// True only for an address that finished the wizard (full_name in the auth
/// user's metadata) — see migrations/011 and 012. An auth user abandoned mid-wizard reads as false so the
/// same person can come back to S05 and carry on.
///
/// Throws like any other Supabase call; callers must not swallow that into
/// "false" or an offline phone looks exactly like a free email address.
Future<bool> emailTaken(String email) async {
  final taken = await _db.rpc('email_taken', params: {'p_email': email.trim()});
  return taken == true;
}

/// UC-02 step 1. Emails a 6-digit code and creates nothing yet.
///
/// Requires the "Confirm signup" *and* "Magic Link" email templates to contain
/// {{ .Token }} — two templates, because GoTrue picks by whether the address is
/// already in auth.users. Both are set (see CLAUDE.md). Six digits is a
/// dashboard setting, not a default: S03's Pinput has exactly six boxes.
Future<void> sendSignUpOtp(String email) =>
    _db.auth.signInWithOtp(email: email.trim(), shouldCreateUser: true);

/// UC-02 step 2. Verifying opens the session the rest of the wizard writes
/// through, so the account only ever exists with a proven email behind it.
Future<void> verifySignUpOtp(String email, String token) async {
  await _db.auth.verifyOTP(
    email: email.trim(),
    token: token,
    type: OtpType.email,
  );
  await registerPushToken();
}

/// Tells a finished account apart from one that stopped mid-wizard, and from a
/// returning user who typed a known email into sign-up.
///
/// The flag is `terms_accepted_at` in the *auth* user's metadata, written only
/// by createAccount() at the last step (S47 / p41). Not `full_name`: Google
/// fills that in on the first sign-in, which let a brand-new Google account
/// skip S46–S47 entirely. Not `users.full_name` either: the trigger in 001
/// fills it with the email's local part. migrations/016 applies the same rule
/// to email_taken() so S05 agrees with this, and backfills accounts that
/// finished before the flag existed.
Future<bool> hasCompletedSignUp() async => signUpCompleted(currentUser?.userMetadata);

/// Pure half of hasCompletedSignUp(), for the unit tests.
bool signUpCompleted(Map<String, dynamic>? meta) =>
    (meta?['terms_accepted_at'] as String?)?.trim().isNotEmpty ?? false;

/// A first Google sign-in has already proven the email and stands in for the
/// password, so it joins the wizard at the profile step (S46 / p51) — the same
/// forms the email path walks through after S45.
void draftFromGoogle() {
  final meta = currentUser?.userMetadata ?? const {};
  signUpDraft
    ..clear()
    ..email = currentUser?.email ?? ''
    ..fullName = ((meta['full_name'] ?? meta['name']) as String?)?.trim() ?? '';
}

/// Last step. The auth user already exists (OTP or Google created it); this is
/// what turns it into a usable account — password, name, health profile.
Future<void> createAccount() async {
  final d = signUpDraft;
  final id = currentUser?.id;
  if (id == null) {
    throw const AuthException('Phiên xác thực đã hết hạn. Vui lòng nhập lại email.');
  }

  // public.users was written by the on_auth_user_created trigger back at OTP
  // time, when the metadata was still empty — so the name lands here.
  await _db.from('users').update({'full_name': d.fullName.trim()}).eq('id', id);

  // Upsert: an account that signed in with Google before S46 existed may have
  // saved a health row from S08 already. Only the columns listed are touched.
  await _db.from('health_profiles').upsert({
    'user_id': id,
    if (d.dateOfBirth != null) 'date_of_birth': d.dateOfBirth,
    if (d.gender != null) 'gender': d.gender,
  }, onConflict: 'user_id');

  // Last, because terms_accepted_at is what hasCompletedSignUp() reads: if a
  // write above fails, the account still reads as unfinished and a retry runs
  // the whole thing again. No password on the Google path — Google is the
  // credential there. Writing terms_accepted_at also fires migration 088's
  // trigger to copy the verified auth phone into public.users.phone.
  await _db.auth.updateUser(UserAttributes(
    password: d.password.isEmpty ? null : d.password,
    data: {
      'full_name': d.fullName.trim(),
      'terms_accepted_at': DateTime.now().toUtc().toIso8601String(),
    },
  ));
  d.clear();
}

// ---------------------------------------------------------------------------
// Phone (DFOI-353). Supabase Auth chuyển yêu cầu OTP cho nhà cung cấp SMS đã cấu hình.
// Mục đích = loại mã của GoTrue: đăng ký/đổi số là phone_change, khôi phục là sms; mã loại này
// không xác minh được loại kia. users.phone do trigger 088 ghi, app không ghi.

/// Vietnamese numbers to E.164, so users.phone (UNIQUE) holds one form per
/// person. Accepts 0912…, 912…, 84912…, +84 912 345 678.
String normalizePhone(String input) {
  var d = input.replaceAll(RegExp(r'[^0-9]'), '');
  if (d.startsWith('84')) {
    d = d.substring(2);
  } else if (d.startsWith('0')) {
    d = d.substring(1);
  }
  return '+84$d';
}

enum PhonePurpose { register, recovery, change }

({PhonePurpose purpose, String phone}) parsePhoneArg(String? arg) {
  final a = arg ?? '';
  final i = a.indexOf(':');
  final p = switch (i < 0 ? '' : a.substring(0, i)) {
    'recovery' => PhonePurpose.recovery,
    'change' => PhonePurpose.change,
    _ => PhonePurpose.register,
  };
  return (purpose: p, phone: i < 0 ? a : a.substring(i + 1));
}

String? validatePhone(String? v) {
  final s = (v ?? '').trim();
  if (s.isEmpty) return 'Vui lòng nhập số điện thoại.';
  if (!RegExp(r'^\+84[35789]\d{8}$').hasMatch(normalizePhone(s))) return 'Số điện thoại không hợp lệ.';
  return null;
}

String maskPhone(String e164) =>
    '+84 ••• ••• ${e164.length < 3 ? e164 : e164.substring(e164.length - 3)}';

/// S46 / p51 / S61. Kiểm số còn trống rồi mới gửi mã phone_change tới số MỚI (AC1, AC2, AC8).
Future<void> sendPhoneChangeOtp(String e164) async {
  final free = await _db.rpc('phone_available', params: {'p_phone': e164}) as bool;
  if (!free) throw const AuthException('Số điện thoại này đã được dùng cho một tài khoản khác.');
  await _db.auth.updateUser(UserAttributes(phone: e164));
}

Future<void> verifyPhoneChangeOtp(String e164, String token) =>
    _db.auth.verifyOTP(type: OtpType.phoneChange, phone: e164, token: token);

/// S04 → S60 'recovery'. Mã sms đăng nhập luôn: phiên đó là phiên khôi phục, S45 'reset' đặt mật khẩu.
Future<void> sendPhoneRecoveryOtp(String e164) async {
  final known = await _db.rpc('phone_registered', params: {'p_phone': e164}) as bool;
  if (!known) throw const AuthException('Số điện thoại chưa được đăng ký.');
  await _db.auth.signInWithOtp(phone: e164, shouldCreateUser: false);
}

Future<void> verifyPhoneRecoveryOtp(String e164, String token) =>
    _db.auth.verifyOTP(type: OtpType.sms, phone: e164, token: token);

// ---------------------------------------------------------------------------
// Validation. Mirrors the rules S45 already lists on screen.

String? validateEmail(String? v) {
  final s = (v ?? '').trim();
  if (s.isEmpty) return 'Vui lòng nhập email.';
  if (!RegExp(r'^[\w.+-]+@[\w-]+(\.[\w-]+)+$').hasMatch(s)) {
    return 'Email không hợp lệ.';
  }
  return null;
}

bool hasMinLength(String p) => p.length >= 8;
bool hasBothCases(String p) =>
    RegExp(r'[a-z]').hasMatch(p) && RegExp(r'[A-Z]').hasMatch(p);
bool hasDigit(String p) => RegExp(r'[0-9]').hasMatch(p);

String? validatePassword(String? v) {
  final p = v ?? '';
  if (p.isEmpty) return 'Vui lòng nhập mật khẩu.';
  if (!hasMinLength(p)) return 'Mật khẩu cần tối thiểu 8 ký tự.';
  if (!hasBothCases(p)) return 'Mật khẩu cần có chữ hoa và chữ thường.';
  if (!hasDigit(p)) return 'Mật khẩu cần ít nhất một chữ số.';
  return null;
}

/// Vietnamese text for whatever the SDK threw, so no screen has to know the
/// shape of a Supabase error.
const _offlineText = 'Không kết nối được máy chủ. Kiểm tra mạng và thử lại.';

/// A request that never came back inside kRequestTimeout, a DNS lookup that
/// failed, a socket that died: all one thing to the person holding the phone.
bool _isOffline(Object e) =>
    e is TimeoutException ||
    e is SocketException ||
    // gotrue wraps the socket failure instead of rethrowing it, so the type is
    // an AuthException and only the text says the network was the problem.
    e is AuthRetryableFetchException ||
    e is ClientException ||
    RegExp('timeout|timed out|socketexception|failed host lookup',
            caseSensitive: false)
        .hasMatch(e.toString());

String authErrorText(Object e) {
  if (_isOffline(e)) return _offlineText;
  if (e is AuthException) {
    final m = e.message.toLowerCase();
    final code = e.code;
    if (m.contains('invalid login credentials')) {
      return 'Email hoặc mật khẩu không đúng.';
    }
    if (code == 'phone_exists') {
      return 'Số điện thoại này đã được dùng cho một tài khoản khác.';
    }
    if (m.contains('already registered') ||
        m.contains('already been registered')) {
      return m.contains('phone')
          ? 'Số điện thoại này đã được dùng cho một tài khoản khác.'
          : 'Email này đã được đăng ký.';
    }
    if (m.contains('email not confirmed')) return 'Email chưa được xác nhận.';
    // Chỉ lộ ra khi Supabase từ chối — app không biết mật khẩu cũ.
    if (m.contains('should be different')) {
      return 'Mật khẩu mới phải khác mật khẩu đang dùng.';
    }
    // "For security purposes, you can only request this after 42 seconds." —
    // khoảng cách 60s mỗi user giữa hai mail, không chứa chữ "rate limit".
    if (code == 'over_sms_send_rate_limit' ||
        m.contains('rate limit') ||
        m.contains('too many') ||
        m.contains('security purposes')) {
      return 'Bạn thử quá nhiều lần. Vui lòng đợi một lát.';
    }
    if (code == 'phone_provider_disabled') {
      return 'Dịch vụ xác minh số điện thoại hiện chưa khả dụng. Vui lòng liên hệ hỗ trợ.';
    }
    if (code == 'sms_send_failed' ||
        (m.contains('sending') &&
            (m.contains('otp') || m.contains('sms') || m.contains('provider')))) {
      // Twilio can reject a valid, unused number when the SMS account is in trial mode.
      if (RegExp(r'\b(?:21608|14111)\b').hasMatch(m) ||
          (m.contains('trial') && (m.contains('verified') || m.contains('invalid to')))) {
        return 'Chưa gửi được mã xác minh. Dịch vụ SMS thử nghiệm chỉ gửi tới số đã được duyệt. Vui lòng liên hệ nhóm hỗ trợ để dùng số thử nghiệm.';
      }
      return 'Dịch vụ SMS chưa gửi được mã xác minh. Vui lòng thử lại sau hoặc liên hệ hỗ trợ nếu lỗi vẫn tiếp diễn.';
    }
    if (code == 'otp_expired' || m.contains('expired') || m.contains('invalid') && m.contains('token')) {
      return 'Mã không đúng hoặc đã hết hạn. Bấm "Gửi lại mã".';
    }
    if (m.contains('invalid phone') || (m.contains('phone number') && m.contains('invalid'))) {
      return 'Số điện thoại không hợp lệ. Vui lòng kiểm tra lại.';
    }
    return e.message;
  }
  if (e is PostgrestException) {
    switch (e.message) {
      case 'ALREADY_IN_GROUP':
        return 'Bạn đang ở trong một nhóm. Hãy rời nhóm hiện tại trước khi tham gia nhóm mới.';
      case 'GROUP_FULL': return 'Nhóm đã đủ 6 thành viên.';
      case 'INVITE_INVALID': return 'Mã mời không hợp lệ, đã hết hạn hoặc đã bị thu hồi.';
      case 'AUTH_REQUIRED': return 'Vui lòng đăng nhập lại.';
      case 'HOST_TRANSFER_FORBIDDEN': return 'Chủ nhóm chỉ có thể giải tán nhóm, không thể chuyển vai trò.';
      case 'INVALID_GROUP_NAME': return 'Tên nhóm cần từ 1 đến 60 ký tự.';
      case 'INVALID_GROUP': return 'Nhóm không còn tồn tại hoặc bạn không có quyền.';
      default: return e.message;
    }
  }
  if (e is Exception) return e.toString().replaceFirst('Exception: ', '');
  return _offlineText;
}

// ---------------------------------------------------------------------------
// fix #3 (Huy 13/11, Option A): tài khoản dược sĩ cũng là người dùng. Lần đầu chuyển sang chế độ người dùng đi qua
// S46 → S47 (hồ sơ + điều khoản người dùng); xong thì `user_mode_ready_at` có trong metadata auth. Chế độ dùng lần
// cuối (`last_mode`: `pharmacist` | `user`) cũng nằm trong metadata auth, nên đăng nhập lại — kể cả ở máy khác — vào
// đúng chế độ đó.

const lastModePharmacist = 'pharmacist';
const lastModeUser = 'user';

/// S46/S47 đang chạy cho dược sĩ chuyển sang chế độ người dùng (không phải đăng ký mới).
bool userModeOnboarding = false;

bool userModeReady([Map<String, dynamic>? meta]) =>
    ((meta ?? currentUser?.userMetadata)?['user_mode_ready_at'] as String?)?.trim().isNotEmpty ?? false;

String? lastMode([Map<String, dynamic>? meta]) => (meta ?? currentUser?.userMetadata)?['last_mode'] as String?;

/// Dược sĩ mở app ở chế độ người dùng khi đã xong S46/S47 và lần cuối dùng chế độ người dùng.
bool prefersUserMode([Map<String, dynamic>? meta]) => userModeReady(meta) && lastMode(meta) == lastModeUser;

/// Ghi chế độ vừa vào. Lỗi (mất mạng) chỉ log: lần sau mở app vào chế độ cũ, không chặn việc chuyển.
Future<void> setLastMode(String mode) async {
  if (currentUser == null || lastMode() == mode) return;
  try {
    await _db.auth.updateUser(UserAttributes(data: {'last_mode': mode}));
  } catch (e) {
    debugPrint('Không ghi được chế độ dùng cuối ($e)');
  }
}

/// Điền sẵn S46 cho dược sĩ: email, tên, số đã xác minh (khỏi gửi lại mã khi giữ nguyên số).
void draftForUserMode({String? fullName}) {
  final user = currentUser;
  final meta = user?.userMetadata ?? const {};
  final phone = (user?.phone ?? '').trim();
  signUpDraft
    ..clear()
    ..email = user?.email ?? ''
    ..fullName = (fullName ?? (meta['full_name'] as String?) ?? '').trim()
    ..phone = phone.isEmpty ? '' : (phone.startsWith('+') ? phone : '+$phone');
  userModeOnboarding = true;
}

/// Bước cuối S47 khi [userModeOnboarding]: lưu hồ sơ người dùng, đánh dấu đã sẵn sàng và chế độ dùng cuối. Không
/// đụng mật khẩu, không ghi lại `terms_accepted_at` (tài khoản đã đăng ký xong ở wizard dược sĩ).
Future<void> completeUserMode() async {
  final d = signUpDraft;
  final id = currentUser?.id;
  if (id == null) throw const AuthException('Phiên đăng nhập đã hết hạn. Vui lòng đăng nhập lại.');
  await _db.from('users').update({'full_name': d.fullName.trim()}).eq('id', id);
  await _db.from('health_profiles').upsert({
    'user_id': id,
    if (d.dateOfBirth != null) 'date_of_birth': d.dateOfBirth,
    if (d.gender != null) 'gender': d.gender,
  }, onConflict: 'user_id');
  await _db.auth.updateUser(UserAttributes(data: {
    'full_name': d.fullName.trim(),
    'user_mode_ready_at': DateTime.now().toUtc().toIso8601String(),
    'user_terms_version': 'v1.1',
    'last_mode': lastModeUser,
  }));
  d.clear();
  userModeOnboarding = false;
}
