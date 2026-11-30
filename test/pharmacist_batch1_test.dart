// Đợt sửa 30/11/2026: DFOI-404 (p14 và thu nhập p11), 405 (bỏ p25/p26), 407 (p05 tự cập nhật),
// 410 (hồ sơ mới nhất), 414 (hộp thư dược sĩ), 415 (chữ thù lao).
import 'dart:convert';

import 'package:drfamilyoi_mobile_pharmacist/features/notifications/inbox.dart';
import 'package:drfamilyoi_mobile_pharmacist/pharmacist/app.dart';
import 'package:drfamilyoi_mobile_pharmacist/pharmacist/data/backend.dart';
import 'package:drfamilyoi_mobile_pharmacist/pharmacist/data/earnings_repo.dart';
import 'package:drfamilyoi_mobile_pharmacist/pharmacist/data/pharmacist_repo.dart';
import 'package:drfamilyoi_mobile_pharmacist/pharmacist/data/rules.dart';
import 'package:drfamilyoi_mobile_pharmacist/pharmacist/data/session.dart';
import 'package:drfamilyoi_mobile_pharmacist/pharmacist/screens/account.dart';
import 'package:drfamilyoi_mobile_pharmacist/pharmacist/screens/duty.dart';
import 'package:drfamilyoi_mobile_pharmacist/pharmacist/screens/registration.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Client giả: ghi lại URL đã giải mã, luôn trả [body].
({SupabaseClient db, List<String> urls}) _db([Object body = const []]) {
  final urls = <String>[];
  final db = SupabaseClient('https://db.test', 'publishable-test-key',
      httpClient: MockClient((r) async {
    urls.add(Uri.decodeFull(r.url.toString()));
    return http.Response(jsonEncode(body), 200,
        headers: {'content-type': 'application/json'}, request: r);
  }));
  return (db: db, urls: urls);
}

Earning _row(String id, String kind, int amount, DateTime createdAt, {String? session, DateTime? month}) => Earning(
    id: id,
    kind: kind,
    amountVnd: amount,
    earnedMonth: month ?? vnMonth(createdAt),
    createdAt: createdAt,
    sessionId: session);

void _phone(WidgetTester tester) {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
}

void main() {
  GoogleFonts.config.allowRuntimeFetching = false;

  group('DFOI-410', () {
    test('phiên lấy hồ sơ mới nhất, không lấy dòng đầu tiên bất kỳ', () async {
      final c = _db(<String, dynamic>{'role': 'PATIENT'});
      await Auth.sessionRow(c.db, 'u1');
      expect(c.urls.single, contains('pharmacist_applications.order=created_at.desc'));
      expect(c.urls.single, contains('pharmacist_applications.limit=1'));
      expect(c.urls.single, contains('id=eq.u1'));
    });
  });

  group('DFOI-414', () {
    test('hộp thư dược sĩ loại thông báo của bệnh nhân', () async {
      final c = _db();
      await InboxRepo.query(c.db, pharmacist: true);
      final url = c.urls.single;
      expect(url, contains('data->>role.is.null,data->>role.neq.PATIENT'));
      expect(url, contains('data->>recipient_role.is.null,data->>recipient_role.neq.PATIENT'));
      expect(url, contains('type=not.in.('));
      for (final t in ['MEDICATION_REMINDER', 'MISSED_DOSE', 'BOOKING_CONFIRMED', 'ORDER_PRICED', 'SUBSCRIPTION_EXPIRED']) {
        expect(url, contains('"$t"'), reason: t);
      }
      // Loại dành cho dược sĩ không bao giờ bị loại.
      for (final t in ['BOOKING_REQUESTED', 'ORDER_NEW', 'PLAN_CALL_REQUEST', 'PAYOUT_PAID', 'BROADCAST']) {
        expect(url, isNot(contains('"$t"')), reason: t);
      }
    });

    test('hộp thư người dùng giữ nguyên, kể cả khi lọc mục và sang trang', () async {
      final c = _db();
      final after = InboxItem(
          id: 'n9', category: 'GENERAL', type: 'X', title: 't', body: '', data: const {},
          createdAt: DateTime.utc(2026, 11, 30), read: true);
      await InboxRepo.query(c.db, pharmacist: false, category: InboxCategory.transaction, after: after);
      expect(c.urls.single, isNot(contains('PATIENT')));
      expect(c.urls.single, isNot(contains('not.in')));
      expect(c.urls.single, contains('category=eq.TRANSACTION'));
      expect(c.urls.single, contains('id.lt.n9'));
    });

    test('dược sĩ sang trang vẫn giữ bộ lọc', () async {
      final c = _db();
      final after = InboxItem(
          id: 'n9', category: 'GENERAL', type: 'X', title: 't', body: '', data: const {},
          createdAt: DateTime.utc(2026, 11, 30), read: true);
      await InboxRepo.query(c.db, pharmacist: true, after: after);
      expect(c.urls.single, contains('id.lt.n9'));
      expect(c.urls.single, contains('data->>role.neq.PATIENT'));
    });
  });

  group('DFOI-404 · sổ thu nhập', () {
    final day = DateTime.utc(2026, 11, 20, 3); // 10:00 giờ VN
    final ledger = [
      _row('1', 'CONSULTATION', 50000, day, session: 's1'),
      _row('2', 'PLAN_CALL', 30000, day, session: 's2'),
      _row('3', 'PLAN_CALL', 30000, day, session: 's2'), // gia hạn: cùng phiên
      _row('4', 'REVERSAL', -20000, day, session: 's0'),
      _row('5', 'CONSULTATION', 40000, DateTime.utc(2026, 10, 20, 3), session: 's9'),
    ];

    test('p11 tính cả cuộc gọi gói; tổng tháng bằng tổng sổ như p29', () {
      final n = DutyNumbers(ledger, null);
      expect(n.payableOn(DateTime(2026, 11, 20)), 2);
      expect(n.earnedOn(DateTime(2026, 11, 20)), 90000);
      expect(n.earnedIn(DateTime(2026, 11)), 90000);
      expect(n.earnedIn(DateTime(2026, 11)), earnedIn(ledger, DateTime(2026, 11)));
    });

    testWidgets('p14 hiện số của dược sĩ, không còn số cứng hay KPI', (tester) async {
      _phone(tester);
      await tester.pumpWidget(MaterialApp(
        home: P14Stats(
          now: () => day,
          load: () async => (
            earnings: ledger,
            profile: const PharmProfile(
                fullName: 'DS. A', licenceNumber: '1', ratingAvg: 4.5, ratingCount: 12, consultationFee: 25000),
          ),
        ),
      ));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('Thu nhập tháng 11/2026'), findsOneWidget);
      expect(find.text('90.000 đ'), findsOneWidget); // thu nhập tháng
      expect(find.text('2'), findsOneWidget); // phiên có thu nhập
      expect(find.text('1 trả phí · 1 theo gói'), findsOneWidget);
      expect(find.text('4.5'), findsOneWidget);
      expect(find.text('Trên 12 lượt'), findsOneWidget);
      expect(find.text('25.000 đ'), findsOneWidget); // giá riêng
      for (final old in ['41', '930', '4.9', '30.000 đ / phiên', 'Tháng 08']) {
        expect(find.textContaining(old), findsNothing, reason: old);
      }
      expect(find.textContaining('KPI'), findsNothing);
    });

    testWidgets('p14 tải lỗi: có Thử lại, không hiện số mẫu', (tester) async {
      _phone(tester);
      var calls = 0;
      await tester.pumpWidget(MaterialApp(
        home: P14Stats(load: () async {
          if (++calls == 1) throw const PharmError('Mất mạng');
          return (earnings: <Earning>[], profile: const PharmProfile(fullName: 'a', licenceNumber: '1'));
        }),
      ));
      await tester.pumpAndSettle();
      expect(find.textContaining(RegExp(r'\d đ')), findsNothing);
      await tester.tap(find.text('Thử lại'));
      await tester.pumpAndSettle();
      expect(find.text('Chưa có đánh giá'), findsOneWidget);
    });
  });

  test('DFOI-405: không còn route p25, p26', () {
    expect(kRoutes.keys, isNot(contains('p25')));
    expect(kRoutes.keys, isNot(contains('p26')));
  });

  group('DFOI-407', () {
    final session = currentSession.value;
    tearDown(() => currentSession.value = session);

    Future<void> open(WidgetTester tester, Future<ApplicationStatus> Function() load) async {
      _phone(tester);
      await tester.pumpWidget(MaterialApp(
        onGenerateRoute: (s) => MaterialPageRoute<void>(
            settings: s,
            builder: (_) => s.name == '/' ? P05PendingReview(load: load) : Text('route ${s.name}')),
      ));
      await tester.pump();
    }

    testWidgets('Admin duyệt thì p05 tự sang p06, không cần bấm', (tester) async {
      var status = 'PENDING';
      var calls = 0;
      await open(tester, () async {
        calls++;
        return ApplicationStatus(status: status);
      });
      expect(calls, 1);
      status = 'APPROVED';
      await tester.pump(const Duration(seconds: 16));
      await tester.pumpAndSettle();
      expect(find.text('route p06'), findsOneWidget);
      await tester.pump(const Duration(seconds: 60));
      expect(calls, 2, reason: 'duyệt xong thì thôi hỏi');
    });

    testWidgets('app quay lại thì hỏi ngay; lỗi ngầm không làm mất màn', (tester) async {
      var calls = 0;
      await open(tester, () async {
        if (++calls > 1) throw const PharmError('Mất mạng');
        return const ApplicationStatus(status: 'PENDING');
      });
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump(const Duration(seconds: 40));
      expect(calls, 1, reason: 'app ở nền thì không hỏi');
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      expect(calls, 2);
      expect(find.text('Nhận hồ sơ'), findsOneWidget);
      expect(find.text('Mất mạng'), findsNothing);
    });

    testWidgets('hồ sơ bị từ chối thì không hỏi lại nữa', (tester) async {
      var calls = 0;
      await open(tester, () async {
        calls++;
        return const ApplicationStatus(status: 'REJECTED');
      });
      await tester.pump(const Duration(seconds: 60));
      expect(calls, 1);
    });
  });

  test('DFOI-415: điều khoản dược sĩ khớp cách trả tiền hiện tại', () {
    final text = pharmacistTermsSections.map((s) => '${s.$1} ${s.$2}').join(' ');
    for (final must in ['0–50.000₫', '70%', '30.000₫', 'miễn phí', 'ngày 05', 'nhà thuốc', '5%', '95%']) {
      expect(text, contains(must), reason: must);
    }
    for (final old in ['mỗi phiên 30.000', 'ghi âm', 'KPI', 'thủ công']) {
      expect(text, isNot(contains(old)), reason: old);
    }
    expect(P41Terms.version, pharmacistTermsVersion);
    expect(pharmacistTermsVersion, 'v2.3');
  });
}
