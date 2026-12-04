// S53 · Tài khoản & bảo mật: email, số điện thoại, liên kết Google. Cùng nguồn với p42 bên
// dược sĩ (identities của Supabase Auth). Không có API liệt kê phiên đăng nhập cho client,
// nên màn chỉ có "đăng xuất các thiết bị khác" (SignOutScope.others).
import 'package:supabase_flutter/supabase_flutter.dart';

SupabaseClient get _db => Supabase.instance.client;

/// Nút "Gỡ liên kết" Google ở S53 và p42 — ẩn theo yêu cầu (04/12/2026), code giữ nguyên.
/// Đổi thành true để hiện lại.
const showUnlinkGoogle = false;

class AccountSecurity {
  final String? phone; // users.phone — 088 chỉ chép số đã xác minh
  final String? email;
  final List<UserIdentity> identities;
  const AccountSecurity({
    this.phone,
    this.email,
    this.identities = const [],
  });

  UserIdentity? get google => identities.where((i) => i.provider == 'google').firstOrNull;
  String? get googleEmail => google?.identityData?['email'] as String? ?? (google == null ? null : email);

  /// Có cách đăng nhập khác ngoài Google (mật khẩu email) thì mới gỡ được Google.
  bool get canUnlinkGoogle => google != null && identities.length > 1;
}

Future<AccountSecurity> loadAccountSecurity() async {
  final uid = _db.auth.currentUser?.id;
  if (uid == null) return const AccountSecurity();
  final userF = _db.from('users').select('phone, email').eq('id', uid).single();
  final identitiesF = _db.auth.getUserIdentities();
  final user = await userF;
  final identities = await identitiesF;
  return AccountSecurity(
    phone: user['phone'] as String?,
    email: user['email'] as String? ?? _db.auth.currentUser?.email,
    identities: identities,
  );
}

Future<void> unlinkIdentity(UserIdentity identity) => _db.auth.unlinkIdentity(identity);

Future<void> signOutOtherDevices() => _db.auth.signOut(scope: SignOutScope.others);

/// `84900000105` → `0900 000 105`; số khác giữ nguyên.
String displayPhone(String raw) {
  final d = raw.replaceAll(RegExp(r'\D'), '');
  final local = d.startsWith('84') && d.length >= 11 ? '0${d.substring(2)}' : d;
  if (local.length != 10) return raw;
  return '${local.substring(0, 4)} ${local.substring(4, 7)} ${local.substring(7)}';
}
