import 'package:drfamilyoi_mobile_pharmacist/core/observability/sentry_setup.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sentry_flutter/sentry_flutter.dart';

void main() {
  test('URLs lose their query string and fragment (phone, email, tokens ride there)', () {
    expect(scrubUrl('https://x.supabase.co/rest/v1/users?select=*&phone=eq.0900000101#a'),
        'https://x.supabase.co/rest/v1/users');
    expect(scrubUrl(null), isNull);
  });

  test('http breadcrumbs keep only method, url without query, status', () {
    final b = Breadcrumb.http(
      url: Uri.parse('https://be.test/api/v1/orders?role=USER'),
      method: 'POST',
      statusCode: 500,
      reason: 'body: {"medicalData": "Tiểu đường"}',
    );
    final out = scrubBreadcrumb(b, Hint())!;
    expect(out.data, {'method': 'POST', 'url': 'https://be.test/api/v1/orders', 'status_code': 500});
  });

  test('breadcrumb messages from consultation chat or AI never leave the device', () {
    final b = Breadcrumb(category: 'console', message: 'Bệnh nhân: tôi bị tiểu đường, uống Metformin');
    expect(scrubBreadcrumb(b, Hint())!.message, isNull);
  });

  test('events lose request data, headers, cookies and query', () async {
    final e = SentryEvent(request: SentryRequest(
      url: 'https://be.test/ai/chat?x=1', method: 'POST', data: {'message': 'đau đầu'},
      headers: {'Authorization': 'Bearer t'}, cookies: 'a=b', queryString: 'x=1'));
    final out = (await scrubEvent(e, Hint()))!;
    expect(out.request!.url, 'https://be.test/ai/chat');
    expect(out.request!.method, 'POST');
    expect(out.request!.data, isNull);
    expect(out.request!.headers, isEmpty);
    expect(out.request!.cookies, isNull);
    expect(out.request!.queryString, isNull);
  });
}
