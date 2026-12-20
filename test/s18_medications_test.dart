// DFOI-320: tab Thuốc (S18) và lối thử chuông chuyển sang S56.
import 'package:drfamilyoi_mobile_pharmacist/core/ui/paged_list.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/rx/medication_tasks.dart';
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
    await tester.scrollUntilVisible(find.text('Metformin').hitTestable(), 100);
    expect(find.text('Metformin'), findsOneWidget);
    expect(find.text('Amoxicillin'), findsNothing);
    expect(find.text('Vitamin D'), findsNothing);

    expect(find.text('Đã kết thúc'), findsOneWidget);
    await tester.tap(find.text('Đã kết thúc'));
    await tester.pumpAndSettle();
    expect(find.text('Amoxicillin'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Vitamin D').hitTestable(), 110);
    expect(find.text('Vitamin D'), findsOneWidget);
    expect(find.text('Metformin'), findsNothing);
    expect(find.text('Đã ngừng'), findsNothing);
  });

  testWidgets('thuốc đã có lịch sử chỉ cho kết thúc và chuyển qua tủ đã kết thúc', (tester) async {
    var med = _med('Thuốc dùng lâu dài', end: DateTime(9999, 12, 31), longTerm: true);
    final actions = <MedicationCloseAction>[];
    await tester.pumpWidget(MaterialApp(
      home: S18(load: () async {
        if (actions.isNotEmpty) throw StateError('reload failed');
        return [med];
      }),
      routes: {
        's19': (_) => S19(
          canRemove: (_) async => false,
          closeMedication: (_, action) async {
            actions.add(action);
            med = {...med, 'status': 'COMPLETED', 'tracking_ended_at': _day(0)};
          },
        ),
      },
    ));
    await tester.pumpAndSettle();
    final name = find.text('Thuốc dùng lâu dài');
    await tester.scrollUntilVisible(name.hitTestable(), 100);
    await tester.tap(name);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Quản lý thuốc'));
    await tester.pumpAndSettle();
    expect(find.text('Xoá khỏi tủ thuốc'), findsNothing);
    await tester.tap(find.text('Kết thúc theo dõi'));
    await tester.pumpAndSettle();
    expect(actions, isEmpty);
    expect(find.textContaining('Lịch sử uống thuốc vẫn được giữ'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('s19-confirm-tracking-action')));
    await tester.pumpAndSettle();
    expect(actions, [MedicationCloseAction.finish]);
    await tester.scrollUntilVisible(name.hitTestable(), 100);
    await tester.tap(name);
    await tester.pumpAndSettle();
    expect(find.text('Chi tiết thuốc'), findsOneWidget);
    expect(find.textContaining('Đã dừng nhắc uống'), findsOneWidget);
    expect(find.text('Lưu thay đổi'), findsNothing);
  });

  testWidgets('xoá thuốc nhập nhầm đòi xác nhận và chỉ gỡ thuốc đã chọn', (tester) async {
    final meds = [
      _med('Thuốc thêm nhầm', end: _day(8)),
      _med('Thuốc còn lại', end: _day(9)),
    ];
    final actions = <MedicationCloseAction>[];
    await tester.pumpWidget(MaterialApp(
      home: S18(load: () async => [...meds]),
      routes: {
        's19': (_) => S19(
          canRemove: (_) async => true,
          closeMedication: (id, action) async {
            actions.add(action);
            meds.removeWhere((item) => item['id'] == id);
          },
        ),
      },
    ));
    await tester.pumpAndSettle();
    final mistaken = find.text('Thuốc thêm nhầm');
    await tester.scrollUntilVisible(mistaken.hitTestable(), 100);
    await tester.tap(mistaken);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Quản lý thuốc'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Xoá khỏi tủ thuốc'));
    await tester.pumpAndSettle();
    expect(find.textContaining('các lịch nhắc của thuốc sẽ được gỡ'), findsOneWidget);
    await tester.tap(find.text('Quay lại'));
    await tester.pumpAndSettle();
    expect(actions, isEmpty);
    await tester.tap(find.byTooltip('Quản lý thuốc'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Xoá khỏi tủ thuốc'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('s19-confirm-tracking-action')));
    await tester.pumpAndSettle();
    expect(actions, [MedicationCloseAction.remove]);
    expect(mistaken, findsNothing);
    expect(meds.single['name'], 'Thuốc còn lại');
  });

  testWidgets('thẻ thuốc đang dùng chỉ hiện tên và tóm tắt số thuốc còn lại', (tester) async {
    await _pump(tester, [
      _med('Metformin', end: _day(2), days: 33),
      _med('Amlodipine', end: DateTime(9999, 12, 31), longTerm: true, stock: 60),
    ]);
    await tester.scrollUntilVisible(find.text('Còn 20 viên').hitTestable(), 100);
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
    expect(find.text('Sắp hết · 1'), findsNothing);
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

  testWidgets('DFOI-470: nhãn lọc không có số, tab chỉ 20 dòng mới nhất, "Xem thêm" mở tiếp',
      (tester) async {
    await _pump(tester, [
      for (var i = 1; i <= 30; i++) _med('Cũ ${i.toString().padLeft(2, '0')}', end: _day(-i), days: 7),
      _med('Metformin', end: _day(10), days: 40),
      _med('Amlodipin', end: _day(5), days: 30, stock: 1),
    ]);
    final page = find.byType(Scrollable).first;
    expect(find.text('Đang dùng'), findsOneWidget);
    expect(find.text('Sắp hết'), findsWidgets);
    expect(find.text('Đã kết thúc'), findsOneWidget);
    expect(find.textContaining(RegExp(r'^(Đang dùng|Sắp hết|Đã kết thúc) ·')), findsNothing);

    await tester.scrollUntilVisible(find.text('Đã kết thúc').hitTestable(), 110, scrollable: page);
    await tester.tap(find.text('Đã kết thúc'));
    await tester.pumpAndSettle();
    expect(tester.widget<PagedSliverList>(find.byType(PagedSliverList)).itemCount, 20);
    // Kết thúc gần nhất lên đầu.
    await tester.scrollUntilVisible(find.text('Cũ 01').hitTestable(), 110, scrollable: page);
    final more = find.text('Xem thêm thuốc đã kết thúc (còn 10)');
    await tester.scrollUntilVisible(more.hitTestable(), 300, scrollable: page);
    await tester.tap(more);
    await tester.pumpAndSettle();
    expect(tester.widget<PagedSliverList>(find.byType(PagedSliverList)).itemCount, 30);
    expect(find.textContaining('Xem thêm thuốc đã kết thúc'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('DFOI-470: từ 8 thuốc mới có ô tìm và tìm được tên thuốc không dấu', (tester) async {
    final seven = [for (var i = 1; i <= 6; i++) _med('Thuốc $i', end: _day(10), days: 40), _med('Thuốc Hạ Áp', end: _day(10), days: 40)];
    await _pump(tester, seven);
    expect(find.byKey(const ValueKey('s18-search')), findsNothing);

    await tester.pumpWidget(const SizedBox());
    await _pump(tester, [...seven, _med('Vitamin C', end: _day(10), days: 40)]);
    final search = find.byKey(const ValueKey('s18-search'));
    await tester.scrollUntilVisible(search, 100, scrollable: find.byType(Scrollable).first);
    expect(search, findsOneWidget);
    await tester.enterText(search, 'ha ap');
    await tester.pumpAndSettle();
    // Danh sách nằm dưới phần "Tủ thuốc" ghim, ngoài màn 800×600: cuộn tới kết quả trước khi tìm.
    await tester.scrollUntilVisible(find.text('Thuốc Hạ Áp'), 110, scrollable: find.byType(Scrollable).first);
    expect(find.text('Thuốc Hạ Áp'), findsOneWidget);
    expect(find.text('Vitamin C'), findsNothing);
    expect(find.text('Đang dùng'), findsOneWidget);

    await tester.enterText(search, 'xyz');
    await tester.pumpAndSettle();
    expect(find.text('Không có thuốc nào khớp "xyz".'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('DFOI-470: "Công cụ" ở đầu màn, không phải cuộn qua tủ thuốc', (tester) async {
    await _pump(tester, [for (var i = 1; i <= 12; i++) _med('Thuốc $i', end: _day(10), days: 40)]);
    await tester.tap(find.byTooltip('Công cụ').hitTestable());
    await tester.pumpAndSettle();
    expect(find.text('Kiểm tra tương tác'), findsOneWidget);
    expect(find.text('Nhật ký uống thuốc'), findsOneWidget);
    expect(find.text('Tra cứu dược thư'), findsOneWidget);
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

  testWidgets('S18 hiển thị nhãn "Theo đơn quét" cho thuốc thêm từ đơn', (tester) async {
    await _pump(tester, [
      {..._med('Amoxicillin 500mg', end: _day(7), stock: 2), 'prescription_locked': true},
      _med('Vitamin C', end: _day(10), stock: 20),
    ]);
    await tester.scrollUntilVisible(find.text('Amoxicillin 500mg').hitTestable(), 100);
    expect(find.text('Theo đơn quét'), findsOneWidget);
    expect(find.text('Sắp hết'), findsNWidgets(2));
    expect(tester.takeException(), isNull);
  });

  testWidgets('S18 lọc được thuốc thêm bằng đơn theo từng trạng thái', (tester) async {
    await _pump(tester, [
      {..._med('Amoxicillin 500mg', end: _day(7), stock: 2), 'prescription_locked': true},
      _med('Vitamin C', end: _day(10), stock: 20),
      {..._med('Paracetamol 500mg', end: _day(-1), stock: 0), 'prescription_locked': true},
      _med('Omeprazol', end: _day(-2), stock: 0),
    ]);

    final page = find.byType(Scrollable).first;
    final chip = find.byKey(const ValueKey('s18-filter-prescription'));
    await tester.scrollUntilVisible(chip.hitTestable(), 100, scrollable: page);
    await tester.tap(chip);
    await tester.pumpAndSettle();

    expect(find.text('Amoxicillin 500mg'), findsOneWidget);
    expect(find.text('Vitamin C'), findsNothing);

    await tester.tap(find.text('Sắp hết').first);
    await tester.pumpAndSettle();
    expect(find.text('Amoxicillin 500mg'), findsOneWidget);
    expect(find.text('Vitamin C'), findsNothing);

    await tester.tap(find.text('Đã kết thúc'));
    await tester.pumpAndSettle();
    expect(find.text('Paracetamol 500mg'), findsOneWidget);
    expect(find.text('Omeprazol'), findsNothing);

    // Tắt bộ lọc: hiện lại thuốc nhập tay.
    await tester.tap(chip);
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Omeprazol').hitTestable(), 100, scrollable: page);
    expect(find.text('Omeprazol'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('S18 hiện thông báo và nút "Xem tất cả thuốc" khi lọc theo đơn không có kết quả', (tester) async {
    await _pump(tester, [
      _med('Vitamin C', end: _day(10), stock: 20),
    ]);

    final chip = find.byKey(const ValueKey('s18-filter-prescription'));
    await tester.scrollUntilVisible(chip.hitTestable(), 100);
    await tester.tap(chip);
    await tester.pumpAndSettle();

    expect(find.text('Chưa có thuốc nào thêm từ đơn.'), findsOneWidget);
    expect(find.text('Vitamin C'), findsNothing);

    await tester.tap(find.text('Xem tất cả thuốc'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Vitamin C').hitTestable(), 100);
    expect(find.text('Vitamin C'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
