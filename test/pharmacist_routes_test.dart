// ponytail: một check duy nhất — mọi route trong kRoutes phải dựng được một
// frame ở đúng khổ thiết kế 390 × 844, không tràn layout.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

import 'package:drfamilyoi_mobile_pharmacist/pharmacist/app.dart';

void main() {
  GoogleFonts.config.allowRuntimeFetching = false;

  testWidgets('mọi route của prototype dược sĩ dựng được ở 390×844', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    for (final name in kRoutes.keys) {
      await tester.pumpWidget(
        // ValueKey bắt buộc: đổi initialRoute trên một MaterialApp đã mount
        // KHÔNG điều hướng lại — không có key thì vòng lặp chỉ dựng lại route đầu tiên.
        MaterialApp(
          key: ValueKey(name),
          initialRoute: name,
          onGenerateRoute: (s) =>
              MaterialPageRoute(builder: kRoutes[s.name]!, settings: s),
        ),
      );
      await tester.pump();
      expect(tester.takeException(), isNull, reason: 'route $name');
    }
  });
}
