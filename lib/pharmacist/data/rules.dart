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

/// Số CCHN, e.g. `04-1198/HCM-CCHN`. Kept loose on purpose: the authoritative
/// check is Admin reading the scanned certificate, this only catches typos.
bool isValidLicenceNumber(String raw) =>
    RegExp(r'^[0-9]{2,5}\s*-\s*[0-9]{3,6}\s*/\s*[A-Za-zÀ-ỹ]{2,10}(-CCHN)?$',
            caseSensitive: false)
        .hasMatch(raw.trim());


// ---------------------------------------------------------------------------
// DFOI-339 · giá tư vấn theo từng dược sĩ.

/// Mức tối thiểu của platform_settings.min_consultation_fee_vnd (086).
/// ponytail: hằng số ở app chỉ để báo lỗi sớm; trigger của 086 mới là chốt chặn.
const kMinConsultationFeeVnd = 50000;

/// Phần dược sĩ nhận sau hoa hồng 30% (platform_settings.commission_rate).
/// ponytail: hằng số; đọc platform_settings khi hoa hồng thật sự đổi.
const kPharmacistShare = 0.7;

int? parseFee(String text) {
  final digits = text.replaceAll(RegExp(r'\D'), '');
  return digits.isEmpty ? null : int.parse(digits);
}

String? feeError(int? fee) {
  if (fee == null) return 'Nhập giá tư vấn đề xuất.';
  if (fee < kMinConsultationFeeVnd) return 'Giá tối thiểu là 50.000 ₫/phiên.';
  if (fee % 1000 != 0) return 'Giá phải chia hết cho 1.000 ₫.';
  return null;
}

int takeHomeVnd(int fee) => (fee * kPharmacistShare).round();

/// "+20%", "−16.7%".
String changePercentText(int from, int to) {
  final p = (to - from) * 100 / from;
  final r = (p * 10).round() / 10;
  final s = r == r.roundToDouble() ? '${r.abs().toInt()}' : '${r.abs()}';
  return '${r < 0 ? '−' : '+'}$s%';
}
