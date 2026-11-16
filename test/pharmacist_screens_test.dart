import 'package:flutter/cupertino.dart';
// ponytail: một file cho các màn dược sĩ có logic hiển thị riêng — dựng màn
// trong khung 390×844 như pharmacist_routes_test, rồi hỏi đúng một điều.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

import 'package:drfamilyoi_mobile_pharmacist/pharmacist/data/backend.dart' show PharmError;
import 'package:drfamilyoi_mobile_pharmacist/pharmacist/data/pharmacist_repo.dart';
import 'package:drfamilyoi_mobile_pharmacist/pharmacist/data/session.dart';
import 'package:drfamilyoi_mobile_pharmacist/pharmacist/screens/bookings.dart';
import 'package:drfamilyoi_mobile_pharmacist/pharmacist/screens/registration.dart';

Future<void> _pump(WidgetTester tester, Widget screen) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(home: screen));
  await tester.pump();
}

void main() {
  GoogleFonts.config.allowRuntimeFetching = false;
  tearDown(() => currentSession.value = PharmSession.sample);

  group('DFOI-24 AC3 · p49', () {
    testWidgets('hiện lý do Admin ghi khi tạm ngưng', (tester) async {
      currentSession.value = const PharmSession(
          stage: PharmStage.suspended, reason: 'Khiếu nại #R-7 đang xử lý');
      await _pump(tester, const P49Suspended());
      expect(find.text('Khiếu nại #R-7 đang xử lý'), findsOneWidget);
      expect(find.textContaining('#R-118'), findsNothing);
    });

    testWidgets('không có lý do thì nói rõ là chưa có', (tester) async {
      currentSession.value =
          const PharmSession(stage: PharmStage.suspended);
      await _pump(tester, const P49Suspended());
      expect(find.text('Admin chưa ghi lý do'), findsOneWidget);
    });

    testWidgets('DFOI-420: tải lý do lỗi thì báo lỗi + Thử lại, không nói "chưa ghi lý do"', (tester) async {
      var calls = 0;
      await _pump(tester, P49Suspended(load: () async {
        if (++calls == 1) throw const PharmError('Mất mạng');
        return 'Khiếu nại #R-9';
      }));
      expect(find.text('Admin chưa ghi lý do'), findsNothing);
      await tester.tap(find.byKey(const ValueKey('p49-retry')));
      await tester.pump(); // future mới: đang tải
      await tester.pump(); // future xong
      expect(find.text('Khiếu nại #R-9'), findsOneWidget);
    });
  });

  group('DFOI-420 · p05/p06', () {
    testWidgets('p05 tải lỗi lần đầu thì không hiện các bước mẫu', (tester) async {
      var calls = 0;
      await _pump(tester, P05PendingReview(load: () async {
        if (++calls == 1) throw const PharmError('Mất mạng');
        return const ApplicationStatus(status: 'PENDING');
      }));
      expect(find.text('Mất mạng'), findsOneWidget);
      expect(find.text('Nhận hồ sơ'), findsNothing);
      await tester.tap(find.byKey(const ValueKey('p05-retry')));
      await tester.pump();
      expect(find.text('Nhận hồ sơ'), findsOneWidget);
    });

    // Tràn 2 px của DFOI-420 không tái hiện được bằng font test (bản cũ cũng qua) — kiểm trên máy thật.
    testWidgets('p06 hiện giá chung 50.000, không còn 30.000', (tester) async {
      tester.view.physicalSize = const Size(412, 915); // Pixel 8
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(const MaterialApp(home: P06Approved()));
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(find.textContaining('30.000', findRichText: true), findsNothing);
      expect(find.textContaining('50.000', findRichText: true), findsOneWidget);
    });
  });

  group('DFOI-384 · p03', () {
    tearDown(ApplicationDraft.current.clear);

    testWidgets('Nơi cấp và Ngày cấp CCHN tách riêng; chưa chọn ngày thì chưa đi tiếp được', (tester) async {
      ApplicationDraft.current
        ..clear()
        ..specialties = ['Dược lâm sàng'];
      await _pump(tester, const P03ApplicationInfo());
      expect(find.text('Nơi cấp'), findsOneWidget);
      expect(find.text('Ngày cấp CCHN'), findsOneWidget);
      expect(find.textContaining('NĂM CẤP'), findsNothing);

      final fields = find.byType(TextField);
      await tester.enterText(fields.at(0), 'Trần Minh Khoa');
      await tester.enterText(fields.at(1), '257/CCHN-D-SYT-TV');
      await tester.enterText(fields.at(2), 'Sở Y tế Trà Vinh');
      await tester.pump();
      expect(find.text('Định dạng chưa đúng, ví dụ 257/CCHN-D-SYT-ĐNA'), findsNothing);
      expect(ApplicationDraft.current.step1Complete, isFalse);

      await tester.tap(find.byKey(const Key('licence-issued-on')));
      await tester.pumpAndSettle();
      expect(find.byType(CupertinoDatePicker), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('date-wheel-done')));
      await tester.pumpAndSettle();
      expect(ApplicationDraft.current.licenceIssuedOn, isNotNull);
      expect(ApplicationDraft.current.licenceIssuedOn!.isAfter(DateTime.now()), isFalse);
    });

    testWidgets('số kiểu cũ 04-1198/HCM-CCHN báo sai định dạng', (tester) async {
      ApplicationDraft.current.clear();
      await _pump(tester, const P03ApplicationInfo());
      await tester.enterText(find.byType(TextField).at(1), '04-1198/HCM-CCHN');
      await tester.pump();
      expect(find.text('Định dạng chưa đúng, ví dụ 257/CCHN-D-SYT-ĐNA'), findsOneWidget);
    });
  });
}
