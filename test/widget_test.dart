// One smoke check: every prototype route must build a frame.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

import 'package:drfamilyoi_mobile_pharmacist/prototype/app.dart';

Widget _app(String route) => MaterialApp(
  key: ValueKey(route),
  initialRoute: route,
  onGenerateRoute: (settings) =>
      MaterialPageRoute(builder: kRoutes[settings.name]!, settings: settings),
);

void main() {
  GoogleFonts.config.allowRuntimeFetching = false;

  testWidgets('mọi route của prototype dựng được', (tester) async {
    for (final name in kRoutes.keys) {
      await tester.pumpWidget(_app(name));
      await tester.pump();
      expect(tester.takeException(), isNull, reason: 'route $name');
    }
  });

  testWidgets('nhánh thứ hai của Segmented dựng được', (tester) async {
    for (final (route, label) in const [
      ('s31', 'ĐẶT LỊCH'),
      ('s51', 'ĐÃ XONG'),
      ('s52', 'NHÓM TÔI THAM GIA'),
      ('s13', '90 NGÀY'),
    ]) {
      await tester.pumpWidget(_app(route));
      await tester.pump();
      await tester.tap(find.text(label));
      await tester.pump();
      expect(tester.takeException(), isNull, reason: 'route $route → $label');
    }
  });
}
