// The data half of the account screens — S07 (Hồ sơ), S08 (Sửa hồ sơ),
// S09 (Hồ sơ sức khỏe).
//
// Own-row only, always. No function here takes a user id: the id comes from the
// session and the RLS policies from 001 ("users read own", "users update own",
// "health_profiles read/insert/update own") enforce the same thing server-side,
// so a screen cannot read or write anyone else's record even by mistake.
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show ValueNotifier;
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../data/models/health_profiles_model.dart';
import '../../data/models/users_model.dart';
import '../auth/auth_service.dart' show isSignedIn, supabaseReady;

SupabaseClient get _db => Supabase.instance.client;
String get _uid => _db.auth.currentUser!.id;

/// True only when there is a real session to read. The prototype tap-through
/// reaches these screens without one — and so does a build with no env.json —
/// so every screen checks this before touching the network or _uid.
bool get profileLive => supabaseReady && isSignedIn;

/// The signed-in account's own name (`users.full_name`, what S07/S08 show and edit), for greetings
/// on S14, the "Bạn" row on S11 and the dose sheets. Fu 18/11: these read the auth metadata
/// `full_name`, which Google refills with the Google account name at every sign-in, so a user who
/// renamed themselves "DrFamilyOi" was still greeted as "Hien". Null until the first read.
final myFullName = ValueNotifier<String?>(null);
String? _myFullNameFor;

/// `users.avatar_url` của chính mình, đọc cùng lượt với tên; S14 vẽ ở góc phải.
final myAvatarUrl = ValueNotifier<String?>(null);
String? _myAvatarFor;

/// Ảnh đại diện của tài khoản đang đăng nhập; null khi chưa đọc được, chưa đặt ảnh, hay là ảnh của tài khoản trước.
String? myAvatar() {
  final user = supabaseReady ? _db.auth.currentUser : null;
  return user != null && _myAvatarFor == user.id ? myAvatarUrl.value : null;
}

/// The name to greet the user with: `users.full_name` once read, else the auth metadata.
String myDisplayName() {
  final user = supabaseReady ? _db.auth.currentUser : null;
  if (user == null) return '';
  final own = _myFullNameFor == user.id ? myFullName.value?.trim() : null;
  if (own != null && own.isNotEmpty) return own;
  final meta = user.userMetadata;
  return ((meta?['full_name'] ?? meta?['name'])?.toString() ?? '').trim();
}

/// Last word of [myDisplayName]: "Nguyễn Thị Lan" → "Lan".
String myGivenName() {
  final name = myDisplayName();
  return name.isEmpty ? '' : name.split(RegExp(r'\s+')).last;
}

/// Reads `users.full_name` and `avatar_url` again. Failures keep the last known values.
Future<void> refreshMyFullName() async {
  if (!profileLive) return;
  final uid = _uid;
  try {
    final row = await _db.from('users').select('full_name, avatar_url').eq('id', uid).maybeSingle();
    if (_db.auth.currentUser?.id != uid) return;
    _setMyFullName(uid, row?['full_name'] as String?);
    _setMyAvatar(uid, row?['avatar_url'] as String?);
  } catch (_) {}
}

void _setMyFullName(String uid, String? name) {
  _myFullNameFor = uid;
  myFullName.value = name?.trim();
}

void _setMyAvatar(String uid, String? url) {
  _myAvatarFor = uid;
  myAvatarUrl.value = url;
}

/// Both tables in one round trip — PostgREST embeds the child rows through the
/// health_profiles.user_id foreign key. The health record can be null for an
/// account that signed in with Google before S46 was part of that path.
Future<(UsersModel, HealthProfilesModel?)> loadProfile() async {
  final row = await _db
      .from('users')
      // Not `*`: 051 hides users.fcm_token, and `*` asks for it.
      .select('id, email, full_name, role, avatar_url, created_at, updated_at, phone, address, '
          'deleted_at, rating_avg, rating_count, health_profiles(*)')
      .eq('id', _uid)
      .single();
  final health = (row['health_profiles'] as List?) ?? const [];
  _setMyFullName(row['id'] as String, row['full_name'] as String?);
  _setMyAvatar(row['id'] as String, row['avatar_url'] as String?);
  return (
    UsersModel.fromJson(row),
    health.isEmpty
        ? null
        : HealthProfilesModel.fromJson(
            Map<String, dynamic>.from(health.first as Map),
          ),
  );
}

/// S08 "Lưu thay đổi". Writes both tables; health_profiles is upserted because
/// the row may not exist yet (see 003 for the unique index it conflicts on).
Future<void> saveProfile({
  required String fullName,
  String? address,
  String? dateOfBirth, // ISO yyyy-MM-dd
  String? gender, // MALE | FEMALE | OTHER
  String? bloodType,
  num? heightCm,
  num? weightKg,
}) async {
  await _db
      .from('users')
      .update({
        'full_name': fullName.trim(),
        'address': _orNull(address),
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      })
      .eq('id', _uid);
  _setMyFullName(_uid, fullName);

  // Only the columns listed here are touched on conflict, so medical_data —
  // written by addHealthRecord below, never by this form — survives a save.
  await _db.from('health_profiles').upsert({
    'user_id': _uid,
    'date_of_birth': dateOfBirth,
    'gender': gender,
    'blood_type': _orNull(bloodType),
    'height_cm': heightCm,
    'weight_kg': weightKg,
  }, onConflict: 'user_id');
}

/// DFOI-36. Updates only personal-profile fields. Phone intentionally remains
/// untouched until the team implements the required OTP verification flow.
/// Health-record fields belong to DFOI-37 and must not be overwritten here.
Future<void> savePersonalProfile({
  required String fullName,
  String? address,
  String? dateOfBirth,
  String? gender,
}) async {
  await _db
      .from('users')
      .update({
        'full_name': fullName.trim(),
        'address': _orNull(address),
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      })
      .eq('id', _uid);
  _setMyFullName(_uid, fullName);

  await _db.from('health_profiles').upsert({
    'user_id': _uid,
    'date_of_birth': dateOfBirth,
    'gender': gender,
  }, onConflict: 'user_id');
}

/// S10. medical_data is free-form jsonb with no row-level structure, so an
/// append is read-modify-write.
/// ponytail: last write wins if the same account edits from two devices at
/// once. A jsonb_set RPC would close that; one person editing their own
/// allergy list does not need it.
Future<void> addHealthRecord({
  required String key, // 'allergies' | 'chronic'
  required String name,
  String? severity,
}) async {
  final row = await _db
      .from('health_profiles')
      .select('medical_data')
      .eq('user_id', _uid)
      .maybeSingle();
  final data = Map<String, dynamic>.from(
    (row?['medical_data'] as Map?) ?? const <String, dynamic>{},
  );
  final list = List<dynamic>.from((data[key] as List?) ?? const []);
  list.add({'name': name.trim(), 'severity': ?severity});
  data[key] = list;
  await _db.from('health_profiles').upsert({
    'user_id': _uid,
    'medical_data': data,
  }, onConflict: 'user_id');
}

/// S08. The bucket keys every object by owner uuid in the first path segment —
/// anything else is rejected by the "avatars write own folder" policy in 004.
/// Requires the `avatars` bucket to be marked Public in the dashboard; the
/// stored URL is a plain public one, and a private bucket would need signed
/// URLs that expire out from under the column.
Future<String> uploadAvatar(String filePath) async => uploadAvatarBytes(
      await File(filePath).readAsBytes(),
      ext: filePath.split('.').last.toLowerCase(),
    );

/// Same as [uploadAvatar] for callers that hold bytes, not a path — the
/// pharmacist half's picker (p08) returns bytes.
Future<String> uploadAvatarBytes(Uint8List bytes, {required String ext}) async {
  final key = '$_uid/avatar.$ext';
  final store = _db.storage.from('avatars');
  await store.uploadBinary(
    key,
    bytes,
    fileOptions: const FileOptions(upsert: true),
  );
  // Same key on every upload, so the URL never changes and both the CDN and
  // Flutter's image cache would keep serving the old photo without this.
  final url =
      '${store.getPublicUrl(key)}'
      '?v=${DateTime.now().millisecondsSinceEpoch}';
  await _db
      .from('users')
      .update({
        'avatar_url': url,
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      })
      .eq('id', _uid);
  _setMyAvatar(_uid, url);
  return url;
}

/// Named adapter used by the production DFOI-36 repository. The older S08
/// prototype still calls [uploadAvatar] directly.
Future<String> uploadAvatarFile(String filePath) => uploadAvatar(filePath);

String? _orNull(String? s) {
  final t = s?.trim() ?? '';
  return t.isEmpty ? null : t;
}

// ---------------------------------------------------------------------------
// Display helpers. Shared by all three screens so the same row never renders
// two different ways.

const genderLabels = {'MALE': 'Nam', 'FEMALE': 'Nữ', 'OTHER': 'Khác'};
const genderCodes = ['MALE', 'FEMALE', 'OTHER'];

/// Vietnamese date order. Null renders as an em dash, not "null".
String dmy(DateTime? d) => d == null
    ? '—'
    : '${d.day.toString().padLeft(2, '0')}/'
          '${d.month.toString().padLeft(2, '0')}/${d.year}';

/// Postgres `date` wants yyyy-MM-dd, and it wants NULL rather than '' when the
/// user never picked a birthday.
String? isoDate(DateTime? d) => d?.toIso8601String().split('T').first;

/// Initials for the avatar. Vietnamese names are family-name-first, so the last
/// two words are the ones people actually go by — "Nguyễn Thị Lan" → "TL".
String initials(String fullName) {
  final parts = fullName
      .trim()
      .split(RegExp(r'\s+'))
      .where((p) => p.isNotEmpty);
  if (parts.isEmpty) return '?';
  final tail = parts.length <= 2 ? parts : parts.skip(parts.length - 2);
  return tail.map((p) => p[0].toUpperCase()).join();
}

/// BMI from the health record, or null when either half is missing.
double? bmi(num? weightKg, num? heightCm) {
  if (weightKg == null || heightCm == null || heightCm == 0) return null;
  final m = heightCm / 100;
  return weightKg / (m * m);
}

String? text(Object? v) {
  final s = v?.toString().trim() ?? '';
  return s.isEmpty ? null : s;
}

/// medical_data.allergies / .chronic → nhãn hiển thị cho S09.
/// S10 ghi `{"name": …, "severity": …}`, nhưng cột này là jsonb tự do và có thể
/// đã chứa chuỗi trần từ nơi khác, nên đọc được cả hai dạng. Có mức độ thì nối
/// vào đúng kiểu bản mockup: "Penicillin · Cao".
List<String> healthList(Map<String, dynamic>? data, String key) {
  final raw = data?[key];
  if (raw is! List) return const [];
  return raw
      .map((e) {
        if (e is! Map) return e.toString().trim();
        final name = (e['name'] ?? '').toString().trim();
        final sev = (e['severity'] ?? '').toString().trim();
        return name.isEmpty || sev.isEmpty ? name : '$name · $sev';
      })
      .where((s) => s.isNotEmpty)
      .toList();
}
