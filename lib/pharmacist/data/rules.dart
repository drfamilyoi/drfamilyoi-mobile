// Business rules that are pure functions — no Supabase, no widgets, so they
// are cheap to test and safe to call from `build`.
// BR-14 (tên chủ tài khoản phải trùng CCHN) and BR-06 (độ mạnh mật khẩu).

/// Vietnamese letters folded to ASCII. Bank account holder names are printed
/// without diacritics (`TRAN MINH KHOA`) while the certificate carries them
/// (`Trần Minh Khoa`), so BR-14 can only be checked after folding.
const _fold = <String, String>{
  'àáạảãâầấậẩẫăằắặẳẵ': 'a',
  'èéẹẻẽêềếệểễ': 'e',
  'ìíịỉĩ': 'i',
  'òóọỏõôồốộổỗơờớợởỡ': 'o',
  'ùúụủũưừứựửữ': 'u',
  'ỳýỵỷỹ': 'y',
  'đ': 'd',
};

/// `Trần Minh Khoa` → `TRAN MINH KHOA`. Drops the `DS.` professional title,
/// folds diacritics, collapses runs of whitespace.
String normalizeName(String raw) {
  var s = raw.toLowerCase().trim();
  s = s.replaceFirst(RegExp(r'^(ds|dr|bs)[.\s]+'), '');
  for (final entry in _fold.entries) {
    for (final ch in entry.key.split('')) {
      s = s.replaceAll(ch, entry.value);
    }
  }
  s = s.replaceAll(RegExp(r'[^a-z0-9 ]'), ' ');
  return s.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).join(' ').toUpperCase();
}

/// BR-14. The payout account holder must be the person on the certificate —
/// submission is blocked before a single file is uploaded when it is not.
bool payoutNameMatchesCertificate(String accountHolder, String certificateName) {
  final a = normalizeName(accountHolder);
  final b = normalizeName(certificateName);
  return a.isNotEmpty && a == b;
}

/// BR-06. `reused` is only known after Supabase rejects the change, so it is
/// passed in rather than guessed at.
class PasswordRules {
  final bool longEnough;
  final bool mixedCase;
  final bool notReused;
  const PasswordRules(
      {required this.longEnough, required this.mixedCase, required this.notReused});

  static const minLength = 12;

  factory PasswordRules.of(String password, {bool notReused = true}) =>
      PasswordRules(
        longEnough: password.length >= minLength,
        mixedCase: RegExp(r'[A-Z]').hasMatch(password) &&
            RegExp(r'[a-z]').hasMatch(password) &&
            RegExp(r'[0-9]').hasMatch(password),
        notReused: notReused,
      );

  bool get ok => longEnough && mixedCase && notReused;
}

/// Trims and lowercases so `  Khoa@AnDuoc.VN ` signs in the same account as
/// `khoa@anduoc.vn`.
String normalizeEmail(String raw) => raw.trim().toLowerCase();

bool isValidEmail(String raw) =>
    RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]{2,}$').hasMatch(normalizeEmail(raw));

/// Vietnamese mobile numbers, stored E.164 for Supabase Auth.
/// `0901234567` / `+84901234567` / `84901234567` all normalize to `+84901234567`.
String? normalizePhone(String raw) {
  final digits = raw.replaceAll(RegExp(r'[^0-9+]'), '');
  final bare = switch (digits) {
    _ when digits.startsWith('+84') => digits.substring(3),
    _ when digits.startsWith('84') && digits.length > 10 => digits.substring(2),
    _ when digits.startsWith('0') => digits.substring(1),
    _ => digits.replaceAll('+', ''),
  };
  if (!RegExp(r'^[1-9][0-9]{8}$').hasMatch(bare)) return null;
  return '+84$bare';
}

/// `'08:30'` → 510. Throws on anything that is not `HH:mm`.
int minutesOfDay(String hhmm) {
  final parts = hhmm.split(':');
  return int.parse(parts[0]) * 60 + int.parse(parts[1]);
}

/// DFOI-192 · two availability windows on the same weekday may not overlap, and
/// a window may not be empty. Returns the index of the first offending window,
/// or null when the whole week is clean.
///
/// Touching windows are fine: `08:00–12:00` then `12:00–17:00` is two windows,
/// not an overlap.
int? firstBadPeriod(List<({int weekday, String startsAt, String endsAt})> periods) {
  for (var i = 0; i < periods.length; i++) {
    final a = periods[i];
    if (minutesOfDay(a.endsAt) <= minutesOfDay(a.startsAt)) return i;
    for (var j = 0; j < i; j++) {
      final b = periods[j];
      if (a.weekday != b.weekday) continue;
      final overlaps = minutesOfDay(a.startsAt) < minutesOfDay(b.endsAt) &&
          minutesOfDay(b.startsAt) < minutesOfDay(a.endsAt);
      if (overlaps) return i;
    }
  }
  return null;
}

/// BR-13 · the private bucket only accepts these, so reject here with a clear
/// message instead of letting Storage answer with a bare 400.
const supportedDocExtensions = {'jpg', 'jpeg', 'png', 'webp', 'pdf'};

/// Số CCHN không khoảng trắng, chữ hoa — dạng BE lưu (`LicenceRules.normalizeLicenceNumber`, DFOI-337).
String normalizeLicenceNumber(String raw) => raw.replaceAll(RegExp(r'\s+'), '').toUpperCase();

/// Số CCHN thật (DFOI-384, cùng luật với BE `LicenceRules`): `257/CCHN-D-SYT-TV`, `0897/CCHN-D-BYT-HB` (mẫu mới)
/// hoặc `16/HNA-CCHND` (mẫu cũ); khoảng trắng thừa như `12/CCHN- D- SYT- BG` vẫn nhận. Không liệt kê tỉnh: kiểm thật
/// là Admin đọc ảnh chứng chỉ, ở đây chỉ bắt gõ nhầm.
/// Số bắt đầu bằng `TEST` (vd. TEST-0001) luôn được nhận và không bị kiểm trùng — để QA nộp hồ sơ thử (Huy 13/11).
bool isValidLicenceNumber(String raw) =>
    isTestLicenceNumber(raw) ||
    RegExp(r'^\d{1,6}/(CCHN-D-(SYT|BYT)-[A-ZĐ]{1,4}|[A-ZĐ]{2,4}-CCHND)$').hasMatch(normalizeLicenceNumber(raw));

bool isTestLicenceNumber(String raw) {
  final n = normalizeLicenceNumber(raw);
  return n.startsWith('TEST') && n.length > 4;
}

/// Số năm hành nghề tối đa: số năm tròn kể từ ngày cấp CCHN tới hôm nay (cấp 2020 thì năm 2026 tối đa 6 năm,
/// khai 10 năm là sai). Chưa có ngày cấp thì null.
int? maxYearsSinceIssued(DateTime? issuedOn, DateTime today) {
  if (issuedOn == null) return null;
  var years = today.year - issuedOn.year;
  if (today.month < issuedOn.month || (today.month == issuedOn.month && today.day < issuedOn.day)) years--;
  return years < 0 ? 0 : years;
}

/// null = hợp lệ (bỏ trống cũng hợp lệ — ô không bắt buộc); ngược lại là câu báo lỗi.
String? yearsExperienceError(int? years, DateTime? issuedOn, DateTime today) {
  if (years == null) return null;
  final max = maxYearsSinceIssued(issuedOn, today);
  if (max == null || years <= max) return null;
  return 'Không thể vượt quá số năm kể từ ngày cấp CCHN (tối đa $max năm).';
}

/// Ngày cấp CCHN hợp lệ: từ 01/01/1990 tới hôm nay (BE `LicenceRules.MIN_ISSUED_ON`, CHECK của DFOI-337).
final licenceIssuedFirst = DateTime(1990);
bool isValidLicenceIssuedOn(DateTime? d, DateTime today) =>
    d != null && !d.isBefore(licenceIssuedFirst) && !DateTime(d.year, d.month, d.day).isAfter(today);

/// Số GPP không khoảng trắng, chữ hoa.
String normalizeGppNumber(String raw) => raw.replaceAll(RegExp(r'\s+'), '').toUpperCase();

/// Số giấy chứng nhận GPP: `1234/GPP`, `56/HCM-GPP`, `512/ĐNA-GPP`, `GPP-0123`, `01-0123/GPP-SYT`…
/// Phải có chữ `GPP` và ít nhất một chữ số, chỉ gồm chữ, số và `/ - .`, 4–40 ký tự. Như số CCHN, kiểm thật
/// là quản trị viên đối chiếu giấy tờ — ở đây chỉ bắt gõ nhầm. Số bắt đầu `TEST` luôn nhận (QA).
bool isValidGppNumber(String raw) {
  final n = normalizeGppNumber(raw);
  if (n.startsWith('TEST') && n.length > 4) return true;
  return n.length >= 4 &&
      n.length <= 40 &&
      n.contains('GPP') &&
      RegExp(r'\d').hasMatch(n) &&
      RegExp(r'^[0-9A-ZĐ/.\-]+$').hasMatch(n) &&
      !RegExp(r'^[/.\-]|[/.\-]$|[/.\-]{2}').hasMatch(n);
}

/// SĐT nhà thuốc: di động 10 số hoặc cố định 11 số (02x…), nhận `+84`/`84` và dấu cách, chấm, gạch.
bool isValidPharmacyPhone(String raw) {
  var d = raw.trim().replaceAll(RegExp(r'[\s.()\-]'), '');
  if (d.startsWith('+84')) {
    d = '0${d.substring(3)}';
  } else if (d.startsWith('84') && d.length >= 11) {
    d = '0${d.substring(2)}';
  }
  return RegExp(r'^0(3|5|7|8|9)\d{8}$').hasMatch(d) || RegExp(r'^02\d{9}$').hasMatch(d);
}

/// Tên nhà thuốc: 2–150 ký tự, có ít nhất một chữ cái.
String? pharmacyNameError(String raw) {
  final v = raw.trim();
  if (v.isEmpty) return 'Nhập tên nhà thuốc.';
  if (v.runes.length < 2) return 'Tên nhà thuốc quá ngắn.';
  if (v.runes.length > 150) return 'Tối đa 150 ký tự.';
  if (!RegExp(r'\p{L}', unicode: true).hasMatch(v)) return 'Tên nhà thuốc phải có chữ.';
  return null;
}
