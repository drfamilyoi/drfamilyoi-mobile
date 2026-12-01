import 'dart:async';

import 'package:drfamilyoi_mobile_pharmacist/features/rx/medication_tasks.dart';
import 'package:drfamilyoi_mobile_pharmacist/prototype/design.dart';
import 'package:drfamilyoi_mobile_pharmacist/prototype/screens/screens_extra.dart';
import 'package:drfamilyoi_mobile_pharmacist/screens/health_report/health_report_export_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

DoseDay _day(String date, {int onTime = 0, int late = 0, int notTaken = 0, int upcoming = 0}) => (
      date: date,
      total: onTime + late + notTaken + upcoming,
      onTime: onTime,
      late: late,
      notTaken: notTaken,
    );

Map<String, dynamic> _dose(String at, DoseOutcome outcome, String name, {String? takenAt}) => {
      'scheduled_at': at,
      'outcome': outcome,
      'taken_at': takenAt,
      'medications': {'name': name},
    };

void main() {
  testWidgets(
    'one row per day, today and yesterday open, older days open on tap',
    (tester) async {
      tester.view.physicalSize = const Size(320, 700);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final ranges = <int?>[];
      final opened = <String>[];
      await tester.pumpWidget(
        MaterialApp(
          theme: appTheme(),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(1.6)),
            child: child!,
          ),
          home: S49(
            today: DateTime.utc(2026, 11, 18, 9),
            loadSummary: ({days}) async => (onTime: 1, late: 0, notTaken: 1, totalRows: 3),
            loadDays: ({days, before, problemsOnly = false}) async {
              ranges.add(days);
              return (
                days: [
                  _day('2026-11-18', onTime: 1, upcoming: 1),
                  _day('2026-11-17', notTaken: 1),
                  _day('2026-11-12', onTime: 4),
                ],
                next: null,
              );
            },
            loadDay: (date) async {
              opened.add(date);
              return switch (date) {
                '2026-11-18' => [
                    _dose('2026-11-18 20:00', DoseOutcome.upcoming, 'Vitamin D3'),
                    _dose('2026-11-18 07:00', DoseOutcome.onTime, 'Vitamin C', takenAt: '2026-11-18T00:10:00Z'),
                  ],
                '2026-11-17' => [_dose('2026-11-17 09:00', DoseOutcome.skipped, 'Vitamin C')],
                _ => [for (var i = 0; i < 4; i++) _dose('2026-11-12 08:00', DoseOutcome.onTime, 'Liều cũ $i')],
              };
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('1 / 2'), findsOneWidget);
      final art = find.byWidgetPredicate(
        (widget) =>
            widget is ClinicalIllustration && widget.art == ClinicalArt.doseLog,
      );
      expect(art.hitTestable(), findsOneWidget);
      expect(
        find.ancestor(of: art, matching: find.byType(ClinicalSpotlight)),
        findsOneWidget,
      );
      expect(opened, ['2026-11-18', '2026-11-17']);
      await tester.scrollUntilVisible(find.text('18/11/2026'), 150);
      expect(find.text('1/1 liều · 1 chưa tới giờ'), findsOneWidget);
      await tester.scrollUntilVisible(find.text('Chưa tới giờ'), 120);
      await tester.scrollUntilVisible(find.text('Đã uống lúc 07:10'), 180);
      await tester.scrollUntilVisible(find.text('0/1 liều · 1 không uống'), 180);
      await tester.scrollUntilVisible(find.text('Bỏ qua'), 160);
      await tester.scrollUntilVisible(find.text('4/4 liều').hitTestable(), 160);
      expect(find.text('Liều cũ 0'), findsNothing);
      await tester.tap(find.text('4/4 liều'));
      await tester.pumpAndSettle();
      expect(opened.last, '2026-11-12');
      await tester.scrollUntilVisible(find.text('Liều cũ 3'), 160);
      tester.state<ScrollableState>(find.byType(Scrollable)).position.jumpTo(0);
      await tester.pumpAndSettle();
      await tester.tap(find.text('30 ngày'));
      await tester.pumpAndSettle();
      expect(ranges, [7, 30]);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('"Chỉ liều bỏ/trễ" asks the server for problem days and hides on-time doses', (tester) async {
    tester.view.physicalSize = const Size(400, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final asked = <bool>[];
    await tester.pumpWidget(
      MaterialApp(
        theme: appTheme(),
        home: S49(
          today: DateTime.utc(2026, 11, 18, 9),
          loadSummary: ({days}) async => (onTime: 1, late: 1, notTaken: 0, totalRows: 2),
          loadDays: ({days, before, problemsOnly = false}) async {
            asked.add(problemsOnly);
            return (
              days: [
                _day('2026-11-18', onTime: 1, late: 1),
                if (!problemsOnly) _day('2026-11-17', onTime: 2),
              ],
              next: null,
            );
          },
          loadDay: (date) async => [
            _dose('$date 20:00', DoseOutcome.late, 'Atorvastatin', takenAt: '${date}T14:00:00Z'),
            _dose('$date 07:00', DoseOutcome.onTime, 'Metformin', takenAt: '${date}T00:05:00Z'),
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('17/11/2026'), findsOneWidget);
    expect(find.text('Metformin'), findsWidgets);

    await tester.tap(find.text('Chỉ liều bỏ/trễ'));
    await tester.pumpAndSettle();
    expect(asked, [false, true]);
    expect(find.text('17/11/2026'), findsNothing);
    expect(find.text('2/2 liều · 1 trễ'), findsOneWidget);
    expect(find.text('Atorvastatin'), findsOneWidget);
    expect(find.text('Metformin'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('uses server totals for every range and pages days on scroll', (tester) async {
    tester.view.physicalSize = const Size(640, 375);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final listRanges = <int?>[];
    final summaryRanges = <int?>[];
    final delayedMonth = Completer<DoseLogSummary>();
    final cursors = <String?>[];
    await tester.pumpWidget(
      MaterialApp(
        theme: appTheme(),
        home: S49(
          today: DateTime.utc(2026, 11, 28, 9),
          loadDay: (date) async => [],
          loadDays: ({days, before, problemsOnly = false}) async {
            listRanges.add(days);
            cursors.add(before);
            final first = days == null && before == null;
            return (
              days: first
                  ? [for (var i = 0; i < 30; i++) _day('2026-10-${(31 - i).toString().padLeft(2, '0')}', onTime: 4)]
                  : [_day('2026-09-30', notTaken: 4)],
              next: first ? '2026-10-02' : null,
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
    expect(find.byTooltip('Xuất báo cáo PDF').hitTestable(), findsOneWidget);

    final position = tester.state<ScrollableState>(find.byType(Scrollable)).position;
    position.jumpTo(position.maxScrollExtent - 180);
    await tester.pumpAndSettle();
    expect(cursors.last, '2026-10-02');
    position.jumpTo(position.maxScrollExtent);
    await tester.pumpAndSettle();
    expect(find.text('30/09/2026'), findsOneWidget);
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
    await tester.tap(find.byTooltip('Xuất báo cáo PDF'));
    await tester.pumpAndSettle();
    expect(find.byType(HealthReportExportScreen), findsOneWidget);
  });

  testWidgets('keeps the list visible when statistics fail and retries', (tester) async {
    var summaryCalls = 0;
    await tester.pumpWidget(
      MaterialApp(
        theme: appTheme(),
        home: S49(
          today: DateTime.utc(2026, 11, 25, 9),
          loadDays: ({days, before, problemsOnly = false}) async =>
              (days: [_day('2026-11-25', onTime: 1)], next: null),
          loadDay: (date) async => [_dose('$date 07:00', DoseOutcome.onTime, 'Vitamin C')],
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
