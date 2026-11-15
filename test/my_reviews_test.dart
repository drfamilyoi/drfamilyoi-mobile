import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/consultation_api.dart';
import 'package:drfamilyoi_mobile_pharmacist/pharmacist/design.dart' show PharmTabBar;
import 'package:drfamilyoi_mobile_pharmacist/pharmacist/screens/reviews.dart';
import 'package:drfamilyoi_mobile_pharmacist/pharmacist/screens/review_history.dart';

http.Response json(Object value) => http.Response.bytes(utf8.encode(jsonEncode(value)), 200);
Map<String, dynamic> page(String id, {bool more = false}) => {
  'ratingAvg': 4.5, 'ratingCount': 25, 'histogram': {'5': 20, '2': 5}, 'hasMore': more,
  'items': [{'sessionId': id, 'rating': 5, 'feedback': '  ', 'topic': id,
    'patientFirstName': 'Lan', 'ratedAt': 'invalid'}],
};
ConsultationApi api(Future<http.Response> Function(http.Request) handler, {String? Function()? account}) =>
  ConsultationApi(client: MockClient(handler), baseUrl: 'https://test.invalid', accessToken: () => 'test', accountId: account);

void main() {
  test('history dates are readable local dates and handle absent or malformed values', () {
    expect(reviewHistoryDate('2026-11-05T14:30:00'), '05/11/2026 14:30');
    expect(reviewHistoryDate(null), 'Không rõ thời gian');
    expect(reviewHistoryDate('invalid'), 'Không rõ thời gian');
  });
  setUp(() => GoogleFonts.config.allowRuntimeFetching = false);
  test('all chips use server ranges, paging metadata and safe dates', () async {
    for (final rating in <int?>[null,5,4,3,2]) {
      final p = await api((r) async {
        expect(r.url.queryParameters['page'], '1');
        expect(r.url.queryParameters['minRating'], rating == null ? null : rating == 2 ? '1' : '$rating');
        expect(r.url.queryParameters['maxRating'], rating == null ? null : '$rating');
        return json(page('old-session'));
      }).reviews(page: 1, minRating: rating == 2 ? 1 : rating, maxRating: rating);
      expect(p.ratingCount, 25);
      expect(p.hasMore, false);
      expect(p.items.single.ratedAt, isNull);
    }
    expect(reviewRelativeDate(null, DateTime(2026)), 'Không rõ ngày');
    expect(reviewRelativeDate(DateTime(2026,1,1),DateTime(2026,1,3)), '2 ngày trước');
  });

  test('account switch rejects an in-flight API result', () async {
    var actor = 'a';
    final pending = Completer<http.Response>();
    final result = api((_) => pending.future, account: () => actor).reviews();
    await Future<void>.delayed(Duration.zero);
    actor = 'b';
    pending.complete(json(page('private')));
    await expectLater(result, throwsA(isA<ConsultationException>()));
  });

  testWidgets('filter reset fences stale page and keeps unfiltered summary', (tester) async {
    final pending = Completer<http.Response>();
    var calls = 0;
    final backend = api((r) async {
      calls++;
      if (calls == 1) return json(page('first'));
      if (calls == 2) return pending.future;
      return json(page('latest'));
    });
    await tester.pumpWidget(MaterialApp(home: P27Reviews(api: backend)));
    await tester.pumpAndSettle();
    expect(find.text('Không có nhận xét'), findsOneWidget);
    await tester.tap(find.text('5 sao')); await tester.pump();
    await tester.tap(find.text('4 sao')); await tester.pumpAndSettle();
    pending.complete(json(page('stale'))); await tester.pumpAndSettle();
    expect(find.textContaining('latest'), findsOneWidget);
    expect(find.textContaining('stale'), findsNothing);
    expect(find.text('25 đánh giá'), findsOneWidget);
  });

  testWidgets('exact history renders note calls and paged chat with no editing actions', (tester) async {
    final paths = <String>[];
    final backend = api((r) async {
      paths.add(r.url.path);
      expect(r.method, 'GET');
      return json({'sessionId':'older-than-50','readOnly':true,'topic':'Thuốc','note':'Ghi chú đã lưu',
        'calls':[{'type':'VOICE','startedAt':'2026-11-01','connectedAt':null}],
        'messages':[{'id':'m1','type':'TEXT','content':'Nội dung cũ','mine':false}], 'nextAfter':null});
    });
    await tester.pumpWidget(MaterialApp(home: ReviewHistory(sessionId:'older-than-50',api:backend)));
    await tester.pumpAndSettle();
    expect(paths, ['/api/v1/pharmacist/reviews/older-than-50/history']);
    expect(find.text('Ghi chú đã lưu'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
    expect(find.text('Lưu'), findsNothing);
    expect(find.textContaining('Nội dung cũ'), findsOneWidget);
  });

  testWidgets('reviews replace a stalled load with a connection error and retry', (tester) async {
    final pending = Completer<http.Response>();
    var calls = 0;
    final backend = ConsultationApi(
      client: MockClient((_) async => ++calls == 1 ? pending.future : json(page('recovered'))),
      baseUrl: 'https://test.invalid',
      accessToken: () => 'test',
      timeout: const Duration(seconds: 1),
    );

    await tester.pumpWidget(MaterialApp(home: P27Reviews(api: backend)));
    await tester.pump();
    expect(find.text('Đang tải đánh giá…'), findsOneWidget);

    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(find.textContaining('Kiểm tra kết nối mạng'), findsOneWidget);
    expect(find.text('Đang tải đánh giá…'), findsNothing);

    await tester.tap(find.text('Thử lại'));
    await tester.pumpAndSettle();
    expect(find.textContaining('recovered'), findsOneWidget);
    expect(find.textContaining('Kiểm tra kết nối mạng'), findsNothing);
    pending.complete(json(page('stale')));
    await tester.pumpAndSettle();
    expect(find.textContaining('stale'), findsNothing);
  });

  testWidgets('reviews explain a server outage and can retry', (tester) async {
    var calls = 0;
    final backend = api((_) async {
      if (++calls == 1) return http.Response('', 503);
      return json(page('recovered'));
    });
    await tester.pumpWidget(MaterialApp(home: P27Reviews(api: backend)));
    await tester.pumpAndSettle();

    expect(find.byType(PharmTabBar), findsNothing);
    expect(find.textContaining('máy chủ không phản hồi'), findsOneWidget);
    expect(find.text(ConsultationApi.busy), findsNothing);
    await tester.tap(find.text('Thử lại'));
    await tester.pumpAndSettle();
    expect(find.textContaining('recovered'), findsOneWidget);
  });

  testWidgets('a failed refresh keeps loaded reviews until a successful retry', (tester) async {
    var calls = 0;
    final backend = api((_) async => switch (++calls) {
      1 => json(page('old-review')),
      2 => http.Response('', 503),
      _ => json(page('new-review')),
    });
    await tester.pumpWidget(MaterialApp(home: P27Reviews(api: backend)));
    await tester.pumpAndSettle();
    await tester.widget<RefreshIndicator>(find.byType(RefreshIndicator)).onRefresh();
    await tester.pumpAndSettle();
    expect(find.textContaining('old-review'), findsOneWidget);
    expect(find.byIcon(Icons.person_outline), findsOneWidget);
    expect(find.textContaining('máy chủ không phản hồi'), findsOneWidget);

    final retry = find.text('Thử lại');
    await tester.ensureVisible(retry);
    await tester.tap(retry);
    await tester.pumpAndSettle();
    expect(find.textContaining('new-review'), findsOneWidget);
    expect(find.textContaining('old-review'), findsNothing);
  });
}
