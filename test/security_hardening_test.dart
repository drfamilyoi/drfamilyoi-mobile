import 'package:drfamilyoi_mobile_pharmacist/core/monitoring/sentry_scrubber.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/auth/secure_local_storage.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/consultation_attachments.dart'
    show safeAttachmentName;
import 'package:drfamilyoi_mobile_pharmacist/features/subscription/payment_webview.dart'
    show isAllowedPaymentWebUrl, parseIntentUrl;
import 'package:drfamilyoi_mobile_pharmacist/pharmacist/data/earnings_repo.dart'
    show exactCommissionVnd;
import 'package:flutter_test/flutter_test.dart';
import 'package:sentry_flutter/sentry_flutter.dart';

class _InMemorySecureStore implements SecureKeyValueStore {
  final Map<String, String> data = {};
  bool throwOnRead = false;

  @override
  Future<String?> read(String key) async {
    if (throwOnRead) throw StateError('Keystore corrupted');
    return data[key];
  }

  @override
  Future<void> write(String key, String value) async {
    data[key] = value;
  }

  @override
  Future<void> delete(String key) async {
    data.remove(key);
  }
}

void main() {
  group('SecureSupabaseLocalStorage', () {
    test('migrates legacy SharedPreferences session once and wipes plaintext key', () async {
      final secure = _InMemorySecureStore();
      final legacy = <String, String>{'sb-test-auth-token': '{"access_token":"abc"}'};

      final storage = SecureSupabaseLocalStorage(
        persistSessionKey: 'sb-test-auth-token',
        secure: secure,
        readLegacy: (k) async => legacy[k],
        removeLegacy: (k) async => legacy.remove(k),
      );

      await storage.initialize();

      expect(await storage.hasAccessToken(), isTrue);
      expect(await storage.accessToken(), '{"access_token":"abc"}');
      expect(legacy.containsKey('sb-test-auth-token'), isFalse);
    });

    test('recovers gracefully when secure keystore read throws corruption error', () async {
      final secure = _InMemorySecureStore()
        ..data['sb-test-auth-token'] = 'corrupted'
        ..throwOnRead = true;

      final storage = SecureSupabaseLocalStorage(
        persistSessionKey: 'sb-test-auth-token',
        secure: secure,
        readLegacy: (_) async => null,
        removeLegacy: (_) async {},
      );

      expect(await storage.accessToken(), isNull);
      expect(secure.data.containsKey('sb-test-auth-token'), isFalse);
    });

    test('removePersistedSession clears both secure and legacy stores', () async {
      final secure = _InMemorySecureStore()..data['sb-test-auth-token'] = 'tok';
      final legacy = <String, String>{'sb-test-auth-token': 'legacy-tok'};

      final storage = SecureSupabaseLocalStorage(
        persistSessionKey: 'sb-test-auth-token',
        secure: secure,
        readLegacy: (k) async => legacy[k],
        removeLegacy: (k) async => legacy.remove(k),
      );

      await storage.removePersistedSession();

      expect(secure.data, isEmpty);
      expect(legacy, isEmpty);
    });
  });

  group('SentryPiiScrubber', () {
    test('redacts emails, Vietnamese phone numbers, JWTs, and Bearer headers', () {
      const jwt = 'eyJhbGciOiJIUzI1NiJ9.eyJzdWIiOiIxMjM0NTY3OCJ9.SflKxwRJSMeKKF2QT4fwpMeJf36POk6yJV_adQssw5c';
      const raw = 'Auth failed for patient@example.com phone 0912345678 / +84987654321 Bearer $jwt';

      final scrubbed = SentryPiiScrubber.scrubText(raw);

      expect(scrubbed, isNot(contains('patient@example.com')));
      expect(scrubbed, isNot(contains('0912345678')));
      expect(scrubbed, isNot(contains('+84987654321')));
      expect(scrubbed, isNot(contains('eyJhbGci')));
      expect(scrubbed, contains('[REDACTED_EMAIL]'));
      expect(scrubbed, contains('[REDACTED_PHONE]'));
    });

    test('strips query parameter values from PostgREST URLs in breadcrumbs', () {
      final crumb = Breadcrumb(
        message: 'GET patient@example.com',
        data: {
          'url': 'https://proj.supabase.co/rest/v1/users?email=eq.patient@example.com&phone=eq.0912345678',
          'account_number': '0071000412',
          'status_code': 200,
        },
      );

      final scrubbed = SentryPiiScrubber.beforeBreadcrumb(crumb, Hint());

      expect(scrubbed, isNotNull);
      expect(scrubbed!.message, 'GET [REDACTED_EMAIL]');
      expect(scrubbed.data!['account_number'], '[REDACTED]');
      expect(scrubbed.data!['url'], isNot(contains('patient@example.com')));
      expect(scrubbed.data!['url'], isNot(contains('0912345678')));
      expect(scrubbed.data!['status_code'], 200);
    });

    test('beforeSend strips user email/username while preserving opaque user id', () {
      final event = SentryEvent(
        message: SentryMessage('Failed for 0912345678'),
        user: SentryUser(id: 'uuid-123', email: 'a@b.com', username: 'secret'),
      );

      final scrubbed = SentryPiiScrubber.beforeSend(event, Hint());

      expect(scrubbed!.user!.id, 'uuid-123');
      expect(scrubbed.user!.email, isNull);
      expect(scrubbed.user!.username, isNull);
      expect(scrubbed.message!.formatted, 'Failed for [REDACTED_PHONE]');
    });
  });

  group('PaymentWebView URL & Intent Security', () {
    test('allows HTTPS gateway URLs and blocks cleartext/data/file/javascript URLs', () {
      expect(isAllowedPaymentWebUrl(Uri.parse('https://sandbox.vnpayment.vn/paymentv2/vpcpay.html'), allowLocalHttp: false), isTrue);
      expect(isAllowedPaymentWebUrl(Uri.parse('about:blank'), allowLocalHttp: false), isTrue);
      expect(isAllowedPaymentWebUrl(Uri.parse('http://evil.example/pay'), allowLocalHttp: false), isFalse);
      expect(isAllowedPaymentWebUrl(Uri.parse('data:text/html,<script>alert(1)</script>'), allowLocalHttp: false), isFalse);
      expect(isAllowedPaymentWebUrl(Uri.parse('file:///data/data/app/shared_prefs/x.xml'), allowLocalHttp: false), isFalse);
      expect(isAllowedPaymentWebUrl(Uri.parse('javascript:alert(1)'), allowLocalHttp: false), isFalse);
      expect(isAllowedPaymentWebUrl(Uri.parse('http://10.0.2.2:8080/payments/return'), allowLocalHttp: true), isTrue);
    });

    test('preserves bank app intent handoff while blocking self-package & unsafe fallback', () {
      final (bankApp, bankFallback) = parseIntentUrl(
        'intent://pay?token=123#Intent;scheme=vcbdigibank;package=com.VCB;S.browser_fallback_url=https%3A%2F%2Fpay.vnpay.vn%2Fpay;end',
        allowLocalHttp: false,
      );
      expect(bankApp?.scheme, 'vcbdigibank');
      expect(bankFallback?.toString(), 'https://pay.vnpay.vn/pay');

      final (selfApp, selfFallback) = parseIntentUrl(
        'intent://open#Intent;scheme=https;package=com.drfamilyoi.drfamilyoi_mobile_pharmacist;end',
        allowLocalHttp: false,
      );
      expect(selfApp, isNull);
      expect(selfFallback, isNull);

      final (jsApp, httpFallback) = parseIntentUrl(
        'intent://x#Intent;scheme=javascript;S.browser_fallback_url=http%3A%2F%2Fevil.example%2Fphish;end',
        allowLocalHttp: false,
      );
      expect(jsApp, isNull);
      expect(httpFallback, isNull);
    });
  });

  group('Attachment Filename & Exact Commission Math', () {
    test('safeAttachmentName strips path traversal and directory separators', () {
      expect(safeAttachmentName('../../etc/passwd'), isNot(contains('..')));
      expect(safeAttachmentName('../../etc/passwd'), isNot(contains('/')));
      expect(safeAttachmentName(r'..\secret\file.pdf'), isNot(contains(r'\')));
    });

    test('exactCommissionVnd matches exact SQL numeric half-up rounding without float drift', () {
      expect(exactCommissionVnd(50000, 0.30), 15000);
      expect(exactCommissionVnd(33333, 0.30), 10000);
      expect(exactCommissionVnd(10005, 0.30), 3002); // 3001.5 -> 3002 half-up
      expect(exactCommissionVnd(100000, 0.05), 5000);
      expect(exactCommissionVnd(0, 0.30), 0);
    });
  });
}
