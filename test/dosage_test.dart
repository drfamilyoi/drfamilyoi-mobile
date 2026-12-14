import 'package:drfamilyoi_mobile_pharmacist/features/rx/medication_tasks.dart';
import 'package:drfamilyoi_mobile_pharmacist/prototype/screens/screens_rx.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _s19(Map<String, dynamic>? args) => MaterialApp(
      onGenerateRoute: (_) => MaterialPageRoute<void>(
        settings: RouteSettings(name: 's19', arguments: args),
        builder: (_) => const S19(),
      ),
    );

void main() {
  group('fmtQty / parseQty', () {
    test('số nguyên không có phần lẻ, số lẻ dùng dấu phẩy', () {
      expect(fmtQty(2), '2');
      expect(fmtQty(2.0), '2');
      expect(fmtQty(0.5), '0,5');
      expect(fmtQty(1.25), '1,25');
    });
    test('N: fmtQty(1.5) và fmtQty(0.50) gọi trực tiếp (FE-25/05, 06)', () {
      expect(fmtQty(1.5), '1,5');
      expect(fmtQty(0.50), '0,5');
    });
    test('nhận cả dấu phẩy lẫn dấu chấm', () {
      expect(parseQty('1,5'), 1.5);
      expect(parseQty(' 0.5 '), 0.5);
      expect(parseQty('abc'), isNull);
    });
  });

  group('Dosage', () {
    test('bản cũ "2 viên (Viên nén)"', () {
      final d = Dosage.parse('2 viên (Viên nén)');
      expect([d.amount, d.unit, d.form], [2, 'viên', 'Viên nén']);
    });
    test('nửa viên và đơn vị khác viên', () {
      expect(Dosage.parse('0,5 viên (Viên nén)').amount, 0.5);
      final insulin = Dosage.parse('10 UI (Thuốc tiêm)');
      expect([insulin.amount, insulin.unit], [10, 'UI']);
      expect(Dosage.parse('5 ml (Siro / Dung dịch)').unit, 'ml');
    });
    test('trợ lý AI gửi "1 viên" không kèm dạng; thiếu đơn vị lấy mặc định của dạng', () {
      expect(Dosage.parse('1 viên').form, 'Viên nén');
      expect(Dosage.parse('5 (Siro / Dung dịch)').unit, 'ml');
    });
    test('encode đọc lại ra đúng giá trị', () {
      const d = Dosage(1.5, 'viên', 'Viên nén');
      expect(d.encode(), '1,5 viên (Viên nén)');
      final back = Dosage.parse(d.encode());
      expect([back.amount, back.unit, back.form], [1.5, 'viên', 'Viên nén']);
    });
    test('TodayDose trừ kho theo liều, kể cả nửa viên', () {
      const half = TodayDose(scheduleId: 'x', date: '2026-10-08', time: '08:00', name: 'Amlodipine', dosage: '0,5 viên (Viên nén)');
      expect(half.quantity, 0.5);
    });
  });

  group('endDateFor', () {
    test('liệu trình có hạn: end_date là ngày uống cuối, tính cả ngày bắt đầu (DFOI-280)', () {
      expect(MedicationTasks.endDateFor(DateTime(2026, 10, 8), 7), DateTime(2026, 10, 14));
      expect(MedicationTasks.endDateFor(DateTime(2026, 10, 8), 1), DateTime(2026, 10, 8));
      expect(MedicationTasks.endDateFor(DateTime(2026, 12, 30), 5), DateTime(2027, 1, 3));
      expect(MedicationTasks.endDateFor(DateTime(2026, 10, 8), 365), DateTime(2027, 10, 7));
    });
    test('durationDaysOf là chiều ngược của endDateFor', () {
      for (final days in [1, 7, 10, 30, 90, 365]) {
        final start = DateTime(2026, 10, 8);
        expect(MedicationTasks.durationDaysOf(start, MedicationTasks.endDateFor(start, days)), days);
      }
      // Thuốc lưu trước DFOI-280 (bắt đầu + 7) đọc ra đúng số ngày chuông reo: 8.
      expect(MedicationTasks.durationDaysOf(DateTime(2026, 10, 8), DateTime(2026, 10, 15)), 8);
    });
    test('dài hạn: 9999-12-31', () {
      final end = MedicationTasks.endDateFor(DateTime(2026, 10, 8), 7, longTerm: true);
      expect(end, DateTime(9999, 12, 31));
      expect(MedicationTasks.isLongTerm(end), isTrue);
    });
  });

  group('S19', () {
    testWidgets('đổi dạng thuốc sang Siro thì đơn vị là ml', (tester) async {
      await tester.pumpWidget(_s19(null));
      await tester.pump();
      expect(find.text('Hiện có (viên)'), findsOneWidget);
      await tester.tap(find.text('Viên nén'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Siro / Dung dịch').last);
      await tester.pumpAndSettle();
      expect(find.text('Hiện có (ml)'), findsOneWidget);
      expect(find.text('ml'), findsWidgets);
    });

    testWidgets('mở thuốc dài hạn đã lưu: hiện "Dài hạn", số còn lại giữ nguyên', (tester) async {
      await tester.pumpWidget(_s19({
        'id': 'p1',
        'name': 'Amlodipine',
        'form': 'Viên nén',
        'dosage_per_time': '0,5 viên',
        'long_term': true,
        'duration_days': 30,
        'start_date': DateTime(2026, 9, 1),
        'stock_quantity': 12.5,
        'remind_before': true,
        'offline_alarm': true,
        'alarm_times': ['08:00'],
      }));
      await tester.pump();
      expect(find.text('Dài hạn'), findsOneWidget);
      expect(find.text('0,5'), findsOneWidget);
      expect(find.text('12,5'), findsOneWidget);
      final course = find.text('Thời gian dùng');
      await tester.ensureVisible(course);
      await tester.tap(course);
      await tester.pump();
      expect(find.text('01/09/2026'), findsOneWidget);
    });

    testWidgets('thêm mới: báo thức sớm mặc định tắt; tắt chuông thì ẩn báo thức sớm', (tester) async {
      await tester.pumpWidget(_s19(null));
      await tester.pump();
      await tester.scrollUntilVisible(find.text('Chuông báo thức'), 200, scrollable: find.byType(Scrollable).first);
      expect(find.text('Báo thức sớm 5 phút'), findsOneWidget);
      await tester.tap(find.text('Chuông báo thức'));
      await tester.pump();
      expect(find.text('Báo thức sớm 5 phút'), findsNothing);
      expect(find.textContaining('không có chuông'), findsOneWidget);
    });
  });
}
