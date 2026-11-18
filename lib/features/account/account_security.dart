// S53 · Tài khoản & bảo mật: số điện thoại, liên kết Google, yêu cầu xoá tài khoản.
// Cùng nguồn dữ liệu với p42 bên dược sĩ: identities của Supabase Auth và bảng
// `account_requests` (013, own-row). Không có API liệt kê phiên đăng nhập cho client,
// nên màn chỉ có "đăng xuất các thiết bị khác" (SignOutScope.others).
import 'package:supabase_flutter/supabase_flutter.dart';

SupabaseClient get _db => Supabase.instance.client;

class AccountSecurity {
  final String? phone; // users.phone — 088 chỉ chép số đã xác minh
  final String? email;
  final List<UserIdentity> identities;
  final String? deleteRequestId;
  final DateTime? deleteEffectiveAt;
  const AccountSecurity({
    this.phone,
    this.email,
    this.identities = const [],
    this.deleteRequestId,
    this.deleteEffectiveAt,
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
  final requestsF = _db
      .from('account_requests')
      .select('id, effective_at')
      .eq('user_id', uid)
      .eq('kind', 'DELETE')
      .eq('status', 'PENDING');
  final user = await userF;
  final identities = await identitiesF;
  final requests = await requestsF;
  final delete = requests.isEmpty ? null : requests.first;
  return AccountSecurity(
    phone: user['phone'] as String?,
    email: user['email'] as String? ?? _db.auth.currentUser?.email,
    identities: identities,
    deleteRequestId: delete?['id'] as String?,
    deleteEffectiveAt: DateTime.tryParse(delete?['effective_at'] as String? ?? ''),
  );
}

Future<void> unlinkIdentity(UserIdentity identity) => _db.auth.unlinkIdentity(identity);

Future<void> signOutOtherDevices() => _db.auth.signOut(scope: SignOutScope.others);

/// BR-09: yêu cầu xoá có 30 ngày chờ, huỷ được trong thời gian đó (giống p42).
Future<void> requestAccountDeletion() async {
  final uid = _db.auth.currentUser?.id;
  if (uid == null) return;
  await _db.from('account_requests').insert({
    'user_id': uid,
    'kind': 'DELETE',
    'effective_at': DateTime.now().add(const Duration(days: 30)).toUtc().toIso8601String(),
  });
}

Future<void> cancelAccountDeletion(String id) =>
    _db.from('account_requests').update({'status': 'CANCELLED'}).eq('id', id);

/// `84900000105` → `0900 000 105`; số khác giữ nguyên.
String displayPhone(String raw) {
  final d = raw.replaceAll(RegExp(r'\D'), '');
  final local = d.startsWith('84') && d.length >= 11 ? '0${d.substring(2)}' : d;
  if (local.length != 10) return raw;
  return '${local.substring(0, 4)} ${local.substring(4, 7)} ${local.substring(7)}';
}
