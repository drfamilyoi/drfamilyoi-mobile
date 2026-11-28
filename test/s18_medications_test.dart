// DFOI-320: tab Thuốc (S18) và lối thử chuông chuyển sang S56.
import 'package:drfamilyoi_mobile_pharmacist/prototype/screens/screens_misc.dart';
import 'package:drfamilyoi_mobile_pharmacist/prototype/screens/screens_rx.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

DateTime _day(int offset) {
  final now = DateTime.now();
  return DateTime(now.year, now.month, now.day + offset);
}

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
    expect(find.text('Thuốc của tôi'), findsOneWidget);
    expect(find.text('Metformin'), findsOneWidget);
    expect(find.text('Amoxicillin'), findsNothing);
    expect(find.text('Vitamin D'), findsNothing);

    await tester.tap(find.text('Đã kết thúc'));
    await tester.pumpAndSettle();
    expect(find.text('Amoxicillin'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Vitamin D').hitTestable(), 110);
    expect(find.text('Vitamin D'), findsOneWidget);
    expect(find.text('Metformin'), findsNothing);
    expect(find.text('Đã ngừng'), findsNothing);
  });

  testWidgets('thẻ thuốc đang dùng chỉ hiện tên và tóm tắt số thuốc còn lại', (tester) async {
    await _pump(tester, [
      _med('Metformin', end: _day(2), days: 33),
      _med('Amlodipine', end: DateTime(9999, 12, 31), longTerm: true, stock: 60),
    ]);
    expect(find.text('Còn 20 viên'), findsOneWidget);
    expect(find.text('Đủ khoảng 10 ngày'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Còn 60 viên').hitTestable(), 100);
    expect(find.text('Còn 60 viên'), findsOneWidget);
    expect(find.text('Đủ khoảng 30 ngày'), findsOneWidget);
    expect(find.text('Dài hạn'), findsNothing);
    expect(find.textContaining('08:00'), findsNothing);
    expect(find.text('Lịch uống hôm nay'), findsOneWidget);
  });

  testWidgets('tủ thuốc giữ thao tác và thẻ sắp hết dễ đọc ở cỡ chữ lớn', (tester) async {
    tester.view.physicalSize = const Size(320, 740);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(1.5)),
        child: child!,
      ),
      home: S18(load: () async => [_med('Vitamin C 500 mg', end: _day(3), stock: 1)]),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Thêm thuốc').hitTestable(), findsOneWidget);
    expect(find.text('Quét đơn thuốc').hitTestable(), findsOneWidget);
    expect(find.text('Lịch uống hôm nay'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Vitamin C 500 mg').hitTestable(), 90);
    expect(find.text('Vitamin C 500 mg'), findsOneWidget);
    expect(find.text('Còn 1 viên'), findsOneWidget);
    expect(find.text('Sắp hết'), findsNWidgets(2));
    expect(tester.takeException(), isNull);
  });

  testWidgets('mở lịch hôm nay từ đầu tủ thuốc', (tester) async {
    var opened = false;
    await tester.pumpWidget(MaterialApp(home: S18(
      load: () async => [],
      onOpenToday: () => opened = true,
    )));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Lịch uống hôm nay'));
    await tester.tap(find.text('Lịch uống hôm nay'));
    expect(opened, isTrue);
  });

  testWidgets('thẻ mua thuốc nằm trên lịch uống và mở trang mua thuốc', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: S18(load: () async => []),
      routes: {'s63': (_) => const Scaffold(body: Text('Trang mua thuốc'))},
    ));
    await tester.pumpAndSettle();
    final shop = find.byKey(const ValueKey('s18-shop-banner'));
    expect(tester.getBottomLeft(shop).dy, lessThan(tester.getTopLeft(find.text('Lịch uống hôm nay')).dy));
    expect(tester.widget<InkWell>(shop).splashColor, isNotNull);
    await tester.tap(shop);
    await tester.pumpAndSettle();
    expect(find.text('Trang mua thuốc'), findsOneWidget);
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
}
