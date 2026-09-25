// ponytail: một file cho các màn dược sĩ có logic hiển thị riêng — dựng màn
// trong khung 390×844 như pharmacist_routes_test, rồi hỏi đúng một điều.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

import 'package:drfamilyoi_mobile_pharmacist/pharmacist/data/session.dart';
import 'package:drfamilyoi_mobile_pharmacist/pharmacist/screens/bookings.dart';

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
  });
}
