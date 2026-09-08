// The data half of the account screens — S07 (Hồ sơ), S08 (Sửa hồ sơ),
// S09 (Hồ sơ sức khỏe).
//
// Own-row only, always. No function here takes a user id: the id comes from the
// session and the RLS policies from 001 ("users read own", "users update own",
// "health_profiles read/insert/update own") enforce the same thing server-side,
// so a screen cannot read or write anyone else's record even by mistake.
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

/// Both tables in one round trip — PostgREST embeds the child rows through the
/// health_profiles.user_id foreign key. The health record is null for anyone who
/// signed up with Google, since that path never collects a birthday.
Future<(UsersModel, HealthProfilesModel?)> loadProfile() async {
  final row = await _db
      .from('users')
      .select('*, health_profiles(*)')
      .eq('id', _uid)
      .single();
  final health = (row['health_profiles'] as List?) ?? const [];
  return (
    UsersModel.fromJson(row),
    health.isEmpty
        ? null
        : HealthProfilesModel.fromJson(
            Map<String, dynamic>.from(health.first as Map)),
  );
}

/// S08 "Lưu thay đổi". Writes both tables; health_profiles is upserted because
/// the row may not exist yet (see 003 for the unique index it conflicts on).
Future<void> saveProfile({
  required String fullName,
  String? phone,
  String? address,
  String? dateOfBirth, // ISO yyyy-MM-dd
  String? gender, // MALE | FEMALE | OTHER
}) async {
  await _db.from('users').update({
    'full_name': fullName.trim(),
    // users.phone is UNIQUE, and '' collides with every other blank row —
    // an empty field has to go in as NULL or the second user to clear their
    // phone gets a duplicate key error instead of a saved profile.
    'phone': _orNull(phone),
    'address': _orNull(address),
    'updated_at': DateTime.now().toUtc().toIso8601String(),
  }).eq('id', _uid);

  await _db.from('health_profiles').upsert({
    'user_id': _uid,
    'date_of_birth': dateOfBirth,
    'gender': gender,
  }, onConflict: 'user_id');
}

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
  final parts = fullName.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty);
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
