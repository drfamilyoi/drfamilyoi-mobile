import 'package:drfamilyoi_mobile_pharmacist/features/rx/medication_tasks.dart';
import 'package:drfamilyoi_mobile_pharmacist/prototype/design.dart';
import 'package:drfamilyoi_mobile_pharmacist/prototype/screens/screens_extra.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets(
    'groups scheduled doses by date and distinguishes taken, skipped and upcoming',
    (tester) async {
      tester.view.physicalSize = const Size(320, 700);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final ranges = <int?>[];
      await tester.pumpWidget(
        MaterialApp(
          theme: appTheme(),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(1.6)),
            child: child!,
          ),
          home: S49(
            load: ({days}) async {
              ranges.add(days);
              return [
                {
                  'scheduled_at': '2026-11-18 20:00',
                  'outcome': DoseOutcome.upcoming,
                  'medications': {'name': 'Vitamin D3'},
                },
                {
                  'scheduled_at': '2026-11-18 07:00',
                  'taken_at': '2026-11-18T00:10:00Z',
                  'outcome': DoseOutcome.onTime,
                  'medications': {'name': 'Vitamin C'},
                },
                {
                  'scheduled_at': '2026-11-17 09:00',
                  'outcome': DoseOutcome.skipped,
                  'medications': {'name': 'Vitamin C'},
                },
              ];
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('1 / 2'), findsOneWidget);
      expect(find.text('18/11/2026'), findsOneWidget);
      expect(find.text('17/11/2026'), findsOneWidget);
      expect(find.text('Giờ hẹn 07:00'), findsOneWidget);
      expect(find.text('Đã uống lúc 07:10'), findsOneWidget);
      expect(find.text('Chưa tới giờ'), findsOneWidget);
      expect(find.text('Bỏ qua'), findsOneWidget);
      await tester.tap(find.text('30 ngày'));
      await tester.pumpAndSettle();
      expect(ranges, [7, 30]);
      expect(tester.takeException(), isNull);
    },
  );
}
