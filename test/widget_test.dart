// ponytail: một check duy nhất — mọi route trong kRoutes phải dựng được một frame.
// Đủ để phát hiện route chết, screen ném exception, hoặc overflow layout.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

import 'package:drfamilyoi_mobile_pharmacist/prototype/app.dart';

void main() {
  GoogleFonts.config.allowRuntimeFetching = false;

  testWidgets('mọi route của prototype dựng được', (tester) async {
    for (final name in kRoutes.keys) {
      await tester.pumpWidget(
        MaterialApp(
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
