/// DFOI-421: định dạng link mời gia đình. QR ở S12 chứa [inviteUrl]; camera hệ thống mở link
/// đó, Android App Links đưa vào app (invite_deep_link.dart), không có app thì web
/// `/invite/:token` (drfamilyoi-frontend) hiện trang tải app.
library;

/// ponytail: host trùng tên service trong render.yaml của drfamilyoi-frontend (chưa deploy).
/// Đổi host thì đổi cả intent filter trong android/app/src/main/AndroidManifest.xml.
const inviteHost = 'drfamilyoi-frontend.onrender.com';

String inviteUrl(String token) => 'https://$inviteHost/invite/$token';

// Mã = 10 ký tự (createInvite), 6 (trước 042) hoặc 32 (cũ hơn nữa); dài nhất thử trước.
const _code = r'([A-Z0-9]{32}|[A-Z0-9]{10}|[A-Z0-9]{6})(?![A-Z0-9])';
final _inLink = RegExp(r'/(?:invite|join)/(?:DFOI-)?' + _code, caseSensitive: false);
final _prefixed = RegExp(r'(?<![A-Z0-9])DFOI-' + _code, caseSensitive: false);
final _bare = RegExp(r'^\s*([A-Z0-9]{32}|[A-Z0-9]{10}|[A-Z0-9]{6})\s*$', caseSensitive: false);

/// Token chuẩn `DFOI-XXXXXXXXXX` từ link mời, cả tin nhắn chia sẻ, mã có/không tiền tố,
/// hoặc null. Mã chỉ đứng trần khi là cả chuỗi — chữ trong URL không bao giờ bị coi là mã.
String? inviteTokenFrom(String raw) {
  // Some scanners hand back the link percent-encoded or with invisible characters around it.
  var text = raw.replaceAll(RegExp(r'[\u200B-\u200D\uFEFF]'), '');
  try {
    text = Uri.decodeFull(text);
  } catch (_) {}
  final m = _inLink.firstMatch(text) ?? _prefixed.firstMatch(text) ?? _bare.firstMatch(text);
  return m == null ? null : 'DFOI-${m.group(1)!.toUpperCase()}';
}
