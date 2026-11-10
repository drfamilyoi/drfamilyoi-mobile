import 'package:drfamilyoi_mobile_pharmacist/features/auth/session_guard.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  tearDown(() => SessionGuardClient.onRevoked = null);

  test('DFOI-388: x-session-revoked triggers sign-out, other responses do not', () async {
    var revoked = 0;
    SessionGuardClient.onRevoked = () => revoked++;
    final client = SessionGuardClient(MockClient((req) async => req.url.path == '/gone'
        ? http.Response('{"error":"session revoked"}', 401, headers: {'x-session-revoked': '1'})
        : http.Response('{"error":"invalid token"}', 401)));

    expect((await client.get(Uri.parse('https://x/ok'))).statusCode, 401);
    expect(revoked, 0);
    final res = await client.get(Uri.parse('https://x/gone'));
    expect(res.statusCode, 401);
    expect(res.body, contains('session revoked'));
    expect(revoked, 1);
  });
}
