// ponytail: một check duy nhất — mọi route trong kRoutes phải dựng được một
// frame ở đúng khổ thiết kế 390 × 844, không tràn layout.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:internet_connection_checker/internet_connection_checker.dart';

import 'package:drfamilyoi_mobile_pharmacist/core/network/connection_banner.dart';
import 'package:drfamilyoi_mobile_pharmacist/pharmacist/app.dart';

void main() {
  GoogleFonts.config.allowRuntimeFetching = false;

  testWidgets('mọi route dược sĩ dựng được ở 390×844 khi mất mạng', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    for (final name in kRoutes.keys) {
      await tester.pumpWidget(
        // ValueKey bắt buộc: đổi initialRoute trên một MaterialApp đã mount
        // KHÔNG điều hướng lại — không có key thì vòng lặp chỉ dựng lại route đầu tiên.
        MaterialApp(
          key: ValueKey(name),
          builder: (_, child) => ConnectionBanner(
            statusChanges: const Stream.empty(),
            checkStatus: () async => InternetConnectionStatus.disconnected,
            serverFailures: const Stream.empty(),
            child: child!,
          ),
          initialRoute: name,
          onGenerateRoute: (s) =>
              MaterialPageRoute(builder: kRoutes[s.name]!, settings: s),
        ),
      );
      await tester.pump();
      expect(find.byIcon(Icons.wifi_off), findsWidgets, reason: 'route $name');
      expect(tester.takeException(), isNull, reason: 'route $name');
    }
  });
}
