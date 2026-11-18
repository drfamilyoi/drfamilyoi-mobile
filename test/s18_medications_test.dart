// DFOI-320: tab Thuốc (S18) và lối thử chuông chuyển sang S56.
import 'package:drfamilyoi_mobile_pharmacist/features/ai/medication_check.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/notifications/inbox_view.dart' show NotificationBell;
import 'package:drfamilyoi_mobile_pharmacist/prototype/screens/screens_misc.dart';
import 'package:drfamilyoi_mobile_pharmacist/prototype/screens/screens_rx.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

DateTime _day(int offset) {
  final now = DateTime.now();
  return DateTime(now.year, now.month, now.day + offset);
}

String _dm(DateTime d) => '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}';

/// Một dòng như MedicationTasks.fetchMedications trả về.
Map<String, dynamic> _med(String name, {required DateTime end, bool longTerm = false, num stock = 20, int? days}) => {
      'id': name,
      'name': name,
      'dosage_per_time': '1 viên',
      'amount': 1,
      'unit': 'viên',
      'doses_per_day': 2,
      'alarm_times': ['08:00', '20:00'],
      'stock_quantity': stock,
      'meal_timing': 'Sau ăn',
      'long_term': longTerm,
      'start_date': _day(-30),
      'end_date': end,
      'duration_days': days,
    };

Future<void> _pump(WidgetTester tester, List<Map<String, dynamic>> meds) async {
  await tester.pumpWidget(MaterialApp(home: S18(load: () async => meds)));
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  testWidgets('thuốc đã qua ngày kết thúc không nằm ở "Đang dùng", có ở "Đã kết thúc"', (tester) async {
    await _pump(tester, [
      _med('Amoxicillin', end: _day(-1), days: 7),
      // Đợt > 365 ngày: fetchMedications để duration_days null, vẫn phải tính là đã kết thúc theo end_date.
      _med('Vitamin D', end: _day(-2)),
      _med('Metformin', end: _day(10), days: 40),
    ]);
    expect(find.text('Metformin'), findsOneWidget);
    expect(find.text('Amoxicillin'), findsNothing);
    expect(find.text('Vitamin D'), findsNothing);

    await tester.tap(find.text('Đã kết thúc'));
    await tester.pumpAndSettle();
    expect(find.text('Amoxicillin'), findsOneWidget);
    expect(find.text('Vitamin D'), findsOneWidget);
    expect(find.text('Metformin'), findsNothing);
    expect(find.text('Đã ngừng'), findsNothing);
  });

  testWidgets('thẻ thuốc luôn có số còn lại, ngày kết thúc hoặc "Dài hạn"', (tester) async {
    await _pump(tester, [
      _med('Metformin', end: _day(2), days: 33),
      _med('Amlodipine', end: DateTime(9999, 12, 31), longTerm: true, stock: 60),
    ]);
    expect(find.text('Còn 20 viên · đủ 10 ngày'), findsOneWidget); // 20 viên, 2 viên/ngày, không sắp hết
    expect(find.text('Còn 3 ngày · tới ${_dm(_day(2))}'), findsOneWidget); // tính cả hôm nay
    expect(find.text('Còn 60 viên · đủ 30 ngày'), findsOneWidget);
    expect(find.text('Dài hạn'), findsOneWidget);
  });

  testWidgets('S18 không còn "Thử chuông báo thức"', (tester) async {
    await _pump(tester, [_med('Metformin', end: _day(10), days: 40)]);
    expect(find.text('Thử chuông báo thức'), findsNothing);
  });

  testWidgets('S56 có "Thử chuông báo thức", hẹn chuông thật qua đường native', (tester) async {
    var scheduled = 0;
    await tester.pumpWidget(MaterialApp(home: S56(testAlarm: () async => scheduled++)));
    await tester.pumpAndSettle();
    final row = find.text('Thử chuông báo thức');
    await tester.scrollUntilVisible(row, 200, scrollable: find.byType(Scrollable).first);
    await tester.tap(row);
    await tester.pump();
    expect(scheduled, 1);
  });

  testWidgets('"Về …" features the medicine with the interaction, not the first one', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: S18(
        load: () async => [
          _med('Metformin', end: _day(10), days: 40),
          _med('Aspirin', end: _day(10), days: 40),
          _med('Warfarin', end: _day(10), days: 40),
        ],
        checkMedications: () async => const MedicationCheck(conflicts: [
          MedicationConflict(type: 'INTERACTION', risk: 'HIGH', drugs: ['Warfarin', 'Aspirin'], message: 'x'),
          MedicationConflict(type: 'ALLERGY', risk: 'CAUTION', drugs: ['Warfarin'], message: 'y'),
        ]),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Về Warfarin'), findsOneWidget);
    expect(find.text('Về Metformin'), findsNothing);
  });

  testWidgets('"Về …" never features a finished medicine', (tester) async {
    await _pump(tester, [_med('Amoxicillin', end: _day(-1), days: 7), _med('Metformin', end: _day(10), days: 40)]);
    expect(find.text('Về Metformin'), findsOneWidget);
  });

  testWidgets('S18 header has the notification bell', (tester) async {
    await _pump(tester, [_med('Metformin', end: _day(10), days: 40)]);
    expect(find.byType(NotificationBell), findsOneWidget);
  });
}
