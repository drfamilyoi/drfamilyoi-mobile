import 'package:flutter_test/flutter_test.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/family/invite_link.dart';

void main() {
  const token = 'DFOI-ABCDE12345';

  test('inviteUrl is an https link on the invite host', () {
    expect(inviteUrl(token), 'https://drfamilyoi-frontend.onrender.com/invite/DFOI-ABCDE12345');
  });

  test('round trip: the QR link gives back the token', () {
    expect(inviteTokenFrom(inviteUrl(token)), token);
  });

  test('accepts typed codes with or without prefix, any case', () {
    expect(inviteTokenFrom('dfoi-abcde12345'), token);
    expect(inviteTokenFrom('  ABCDE12345 '), token);
    expect(inviteTokenFrom('DFOI-ABC123'), 'DFOI-ABC123'); // 6-char code from before 042
  });

  test('accepts the old copied link format', () {
    expect(inviteTokenFrom('drfamilyoi.vn/join/DFOI-ABCDE12345'), token);
  });

  test('finds the token inside the whole share message', () {
    const msg = 'Mời bạn vào nhóm gia đình "Nhà Khoa" trên DrFamilyOi.\n'
        'Mở liên kết: https://drfamilyoi-frontend.onrender.com/invite/DFOI-ABCDE12345\n'
        'Hoặc nhập mã: DFOI-ABCDE12345';
    expect(inviteTokenFrom(msg), token);
  });

  test('does not mistake URL words for a code', () {
    expect(inviteTokenFrom('https://drfamilyoi-frontend.onrender.com/'), isNull);
    expect(inviteTokenFrom('https://drfamilyoi-frontend.onrender.com/invite/'), isNull);
  });

  test('rejects garbage', () {
    expect(inviteTokenFrom(''), isNull);
    expect(inviteTokenFrom('hello'), isNull);
    expect(inviteTokenFrom('DFOI-ABCDE1234'), isNull); // 9 chars
    expect(inviteTokenFrom('DFOI-ABCDE12345XYZ'), isNull); // 13 chars
  });

  test('reads percent-encoded links and ignores invisible characters', () {
    expect(inviteTokenFrom('https://drfamilyoi-frontend.onrender.com/invite/DFOI%2DABCDE12345'), token);
    expect(inviteTokenFrom('\u200Bhttps://drfamilyoi-frontend.onrender.com/invite/DFOI-ABCDE12345\uFEFF'), token);
    expect(inviteTokenFrom('%E0%A4%A'), isNull); // malformed escape does not throw
  });
}
