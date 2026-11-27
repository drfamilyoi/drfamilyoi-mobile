import 'dart:async';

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
            loadSummary: ({days}) async =>
                (onTime: 1, late: 0, notTaken: 1, totalRows: 3),
            load: ({days, before}) async {
              ranges.add(days);
              return (
                rows: [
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
                ],
                next: null,
              );
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('1 / 2'), findsOneWidget);
      await tester.scrollUntilVisible(find.text('18/11/2026'), 150);
      await tester.scrollUntilVisible(find.text('Chưa tới giờ'), 120);
      await tester.scrollUntilVisible(find.text('Đã uống lúc 07:10'), 180);
      expect(find.text('Giờ hẹn 07:00'), findsOneWidget);
      await tester.scrollUntilVisible(find.text('17/11/2026'), 180);
      await tester.scrollUntilVisible(find.text('Bỏ qua'), 160);
      tester.state<ScrollableState>(find.byType(Scrollable)).position.jumpTo(0);
      await tester.pumpAndSettle();
      await tester.tap(find.text('30 ngày'));
      await tester.pumpAndSettle();
      expect(ranges, [7, 30]);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('uses server totals beyond 500 rows for every range', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(640, 375);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final listRanges = <int?>[];
    final summaryRanges = <int?>[];
    final delayedMonth = Completer<DoseLogSummary>();
    const next = (date: '2026-11-25', time: '07:00:00', id: '24');
    final cursors = <DoseLogCursor?>[];
    await tester.pumpWidget(
      MaterialApp(
        theme: appTheme(),
        home: S49(
          load: ({days, before}) async {
            listRanges.add(days);
            cursors.add(before);
            return (
              rows: List.generate(
                days == null && before == null ? 24 : 1,
                (_) => {
                  'scheduled_at': '2026-11-25 07:00',
                  'outcome': DoseOutcome.onTime,
                  if (before != null) 'medications': {'name': 'Liều cũ hơn'},
                },
              ),
              next: days == null && before == null ? next : null,
            );
          },
          loadSummary: ({days}) async {
            summaryRanges.add(days);
            return switch (days) {
              7 => (onTime: 1, late: 0, notTaken: 0, totalRows: 1),
              30 => await delayedMonth.future,
              _ => (onTime: 590, late: 40, notTaken: 70, totalRows: 710),
            };
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('1 / 1'), findsOneWidget);

    await tester.tap(find.text('30 ngày'));
    await tester.pump();
    expect(find.text('1 / 1'), findsNothing);
    expect(find.byType(LinearProgressIndicator), findsOneWidget);

    await tester.tap(find.text('Tất cả'));
    await tester.pumpAndSettle();
    expect(find.text('630 / 700'), findsOneWidget);
    expect(find.text('590 đúng giờ'), findsOneWidget);
    expect(find.text('40 uống trễ'), findsOneWidget);
    expect(find.text('70 không uống'), findsOneWidget);
    expect(find.text('24 / 24'), findsNothing);
    expect(find.text('Xuất báo cáo PDF').hitTestable(), findsOneWidget);

    final position = tester
        .state<ScrollableState>(find.byType(Scrollable))
        .position;
    position.jumpTo(position.maxScrollExtent - 180);
    await tester.pumpAndSettle();
    expect(cursors.last, next);
    expect(find.text('Xuất báo cáo PDF').hitTestable(), findsOneWidget);
    position.jumpTo(position.maxScrollExtent);
    await tester.pumpAndSettle();
    expect(find.text('Liều cũ hơn'), findsOneWidget);
    expect(find.text('Đã tải hết danh sách.'), findsOneWidget);
    position.jumpTo(0);
    await tester.pumpAndSettle();

    delayedMonth.complete((onTime: 5, late: 0, notTaken: 0, totalRows: 5));
    await tester.pumpAndSettle();
    expect(find.text('630 / 700'), findsOneWidget);
    expect(find.text('5 / 5'), findsNothing);
    await tester.tap(find.text('30 ngày'));
    await tester.pumpAndSettle();
    expect(find.text('5 / 5'), findsOneWidget);
    expect(find.text('630 / 700'), findsNothing);
    expect(listRanges, [7, 30, null, null, 30]);
    expect(summaryRanges, [7, 30, null, 30]);
    expect(tester.takeException(), isNull);
  });

  testWidgets('keeps the list visible when statistics fail and retries', (
    tester,
  ) async {
    var summaryCalls = 0;
    await tester.pumpWidget(
      MaterialApp(
        theme: appTheme(),
        home: S49(
          load: ({days, before}) async => (
            rows: [
              {
                'scheduled_at': '2026-11-25 07:00',
                'outcome': DoseOutcome.onTime,
                'medications': {'name': 'Vitamin C'},
              },
            ],
            next: null,
          ),
          loadSummary: ({days}) async {
            if (summaryCalls++ == 0) throw StateError('unavailable');
            return (onTime: 1, late: 0, notTaken: 0, totalRows: 1);
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Vitamin C'), findsOneWidget);
    expect(find.text('Chưa tải được số liệu uống thuốc.'), findsOneWidget);
    expect(find.text('1 / 1'), findsNothing);

    await tester.tap(find.text('Thử lại'));
    await tester.pumpAndSettle();
    expect(find.text('1 / 1'), findsOneWidget);
    expect(find.text('Chưa tải được số liệu uống thuốc.'), findsNothing);
  });
}
