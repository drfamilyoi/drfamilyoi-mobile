import 'package:drfamilyoi_mobile_pharmacist/pharmacist/data/pharmacist_repo.dart';
import 'package:drfamilyoi_mobile_pharmacist/pharmacist/design.dart';
import 'package:drfamilyoi_mobile_pharmacist/pharmacist/screens/duty.dart';
import 'package:drfamilyoi_mobile_pharmacist/pharmacist/setup_tour.dart';
import 'package:drfamilyoi_mobile_pharmacist/pharmacist/tab_shell.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

void main() {
  GoogleFonts.config.allowRuntimeFetching = false;

  testWidgets(
    'an already-on-duty pharmacist stays on duty and advances left to right',
    (tester) async {
      tester.view.physicalSize = const Size(390, 840);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      const profile = PharmProfile(
        fullName: 'Dược sĩ kiểm thử',
        licenceNumber: 'TEST-SETUP',
        onDuty: true,
        consultationSetupComplete: false,
      );
      final writes = <bool>[];
      final observer = RouteObserver<ModalRoute<dynamic>>();
      await tester.pumpWidget(
        MaterialApp(
          navigatorObservers: [observer],
          builder: (_, child) => PharmacistSetupHost(
            loadProfile: () async => profile,
            child: child!,
          ),
          home: PharmacistTabShell(
            initialRoute: 'p11',
            observer: observer,
            bottomNavigationBuilder: (_, route) => PharmTabBar(active: route),
            builderFor: (route) =>
                (_) => route == 'p11'
                ? P11DutyConsole(
                    load: () async => profile,
                    save: (value) async => writes.add(value),
                  )
                : Scaffold(body: Center(child: Text('Tab $route'))),
          ),
        ),
      );
      Future<void> frame() async {
        for (var i = 0; i < 6; i++) {
          await tester.pump(const Duration(milliseconds: 80));
        }
      }

      await frame();
      expect(find.text('Bỏ qua'), findsNothing);
      expect(find.text('Ra ca'), findsNothing);
      await tester.tap(find.widgetWithText(Btn, 'Vào ca'));
      await frame();
      expect(writes, isEmpty);
      for (final (label, route) in [
        ('Hàng đợi', 'p17'),
        ('Lịch hẹn', 'p46'),
        ('Thu nhập', 'p29'),
        ('Tôi', 'p07'),
      ]) {
        await tester.tap(find.bySemanticsLabel(label));
        await frame();
        expect(find.text('Tab $route'), findsOneWidget);
      }
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
