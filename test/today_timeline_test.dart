import 'package:drfamilyoi_mobile_pharmacist/features/rx/medication_tasks.dart';
import 'package:drfamilyoi_mobile_pharmacist/prototype/screens/screens_today.dart';
import 'package:drfamilyoi_mobile_pharmacist/prototype_v2/design.dart' show Slot;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

String _date(DateTime d) =>
    '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
String _hm(DateTime d) =>
    '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

/// Cữ cách bây giờ [offset] (âm = đã qua). Giữ trong cùng ngày để test không lệch lúc nửa đêm.
TodayDose _dose(String name, Duration offset, {String? status, String? takenAt}) {
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  var slot = now.add(offset);
  if (slot.isBefore(today)) slot = today;
  if (!slot.isBefore(today.add(const Duration(days: 1)))) slot = today.add(const Duration(hours: 23, minutes: 59));
  return TodayDose(
    scheduleId: '22222222-2222-2222-2222-22222222222${name.length % 10}',
    date: _date(today),
    time: _hm(slot),
    name: name,
    dosage: '2 viên (Viên nén)',
    instructions: 'Bữa ăn: Sau ăn',
    status: status,
    takenAt: takenAt,
  );
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('TodayDose', () {
    test('meta và số viên đọc từ dosage/instructions', () {
      final d = _dose('Metformin', Duration.zero);
      expect(d.meta, '2 viên · Sau ăn');
      expect(d.quantity, 2);
    });

    test('đánh dấu được khi đã tới giờ hoặc còn dưới 60 phút, không khi đã xong', () {
      final now = DateTime.now();
      final soon = _dose('A', const Duration(minutes: 30));
      final past = _dose('B', const Duration(minutes: -90));
      final taken = _dose('C', const Duration(minutes: -90), status: 'TAKEN');
      final skipped = _dose('D', const Duration(minutes: -90), status: 'SKIPPED');
      if (soon.time != '23:59') expect(soon.canMarkAt(now), isTrue);
      expect(past.canMarkAt(now), isTrue);
      expect(taken.canMarkAt(now), isFalse);
      expect(skipped.canMarkAt(now), isFalse);
    });
  });

  group('S14 timeline', () {
    testWidgets('hiện liều thật: đã uống, tới giờ, chưa đến', (tester) async {
      final nextAt = DateTime.now().add(const Duration(hours: 3));
      await tester.pumpWidget(MaterialApp(
        home: S14(loadDoses: () async => [
          _dose('Amlodipine', const Duration(hours: -2), status: 'TAKEN', takenAt: DateTime.now().toUtc().toIso8601String()),
          _dose('Insulin', const Duration(minutes: -5)),
          TodayDose(
            scheduleId: 'next',
            date: _date(nextAt),
            time: _hm(nextAt),
            name: 'Atorvastatin',
            dosage: '2 viên',
          ),
        ]),
      ));
      await tester.pump();
      await tester.pump();

      // Amlodipine đã uống: buổi của nó có thể đã thu gọn, nên chỉ kiểm hai liều còn mở.
      final schedule = find.byKey(const ValueKey('today-schedule'));
      expect(find.descendant(of: schedule, matching: find.text('2 viên Insulin')), findsOneWidget);
      expect(find.descendant(of: schedule, matching: find.text('2 viên Atorvastatin')), findsOneWidget);
      expect(find.descendant(of: schedule, matching: find.text(_hm(nextAt))), findsOneWidget);
      expect(find.text('Sắp tới'), findsNothing);
      expect(find.text('Đã uống 1/3 liều hôm nay'), findsOneWidget);
      expect(find.textContaining('Cần uống ngay'), findsOneWidget);
      // Không còn dữ liệu mẫu cũ.
      expect(find.text('Metformin 500mg'), findsNothing);
      expect(find.text('Chào bà Lan'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('quá giờ 30 phút mà chưa uống → đỏ, vẫn bấm được', (tester) async {
      if (DateTime.now().hour < 2) return;
      final late = _dose('Insulin', const Duration(minutes: -90));
      await tester.pumpWidget(MaterialApp(
        home: S14(loadDoses: () async => [late]),
      ));
      await tester.pump();
      await tester.pump();
      final schedule = find.byKey(const ValueKey('today-schedule'));
      Finder inSchedule(String label) => find.descendant(of: schedule, matching: find.text(label));
      final label = inSchedule('2 viên Insulin');
      final meal = inSchedule('Sau ăn');
      final status = inSchedule('Quá giờ');
      expect(meal, findsOneWidget);
      expect(status, findsOneWidget);
      expect(tester.getTopLeft(label).dy, lessThan(tester.getTopLeft(meal).dy));
      expect(tester.getTopLeft(meal).dy, lessThan(tester.getTopLeft(status).dy));
      expect(find.text('Đã quá giờ uống'), findsOneWidget);
      expect(find.text('Giờ hẹn ${late.time}'), findsOneWidget);
      final reminder = find.byKey(const ValueKey('today-dose-reminder'));
      final decoration = tester.widget<Container>(reminder).decoration! as BoxDecoration;
      expect(decoration.gradient, isA<LinearGradient>());
      expect(find.descendant(of: reminder, matching: find.text('2 viên Insulin')), findsOneWidget);
      expect(find.text('2 viên'), findsNothing);
      expect(find.text('Ghi đã uống'), findsOneWidget);
    });

    testWidgets('không có liều nào hôm nay', (tester) async {
      await tester.pumpWidget(MaterialApp(home: S14(loadDoses: () async => [])));
      await tester.pump();
      await tester.pump();
      expect(find.textContaining('Hôm nay không có liều nào'), findsOneWidget);
    });

    testWidgets('lỗi tải thì có nút thử lại', (tester) async {
      var calls = 0;
      await tester.pumpWidget(MaterialApp(
        home: S14(loadDoses: () async {
          calls++;
          if (calls == 1) throw Exception('offline');
          return [];
        }),
      ));
      await tester.pump();
      await tester.pump();
      expect(find.text('Chưa tải được lịch hôm nay. Kiểm tra mạng rồi thử lại.'), findsOneWidget);
      await tester.tap(find.text('Thử lại').first); // thẻ mẹo cũng có nút thử lại
      await tester.pump();
      await tester.pump();
      expect(calls, 2);
      expect(find.textContaining('Hôm nay không có liều nào'), findsOneWidget);
    });
  });

  group('S15', () {
    testWidgets('S14 tải lại trạng thái khi màn xác nhận báo từ chối', (tester) async {
      var loads = 0;
      final dose = _dose('A', Duration.zero);
      await tester.pumpWidget(MaterialApp(home: S14(loadDoses: () async {
        loads++;
        return loads == 1 ? [dose] : [];
      })));
      await tester.pumpAndSettle();
      final before = loads;
      Navigator.of(tester.element(find.byType(S14))).push(MaterialPageRoute<void>(
        builder: (_) => S15(doses: [dose], recordTaken: (_) async => throw const DoseNotApplied('UNAVAILABLE')),
      ));
      await tester.pumpAndSettle();
      expect(loads, greaterThan(before));
      await tester.tap(find.text('Về trang Hôm nay'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Hôm nay không có liều nào'), findsOneWidget);
    });

    for (final reason in ['STALE', 'UNAVAILABLE']) {
      testWidgets('$reason không hiện thành công và yêu cầu tải lại lịch', (tester) async {
        final before = MedicationTasks.doseRefresh.value;
        final error = DoseNotApplied(reason);
        await tester.pumpWidget(MaterialApp(
          home: S15(doses: [_dose('A', Duration.zero)], recordTaken: (_) async => throw error),
        ));
        await tester.pumpAndSettle();
        expect(find.textContaining(error.message), findsOneWidget);
        expect(find.text('Đã lưu'), findsNothing);
        expect(find.textContaining('Đã ghi nhận'), findsNothing);
        expect(find.text('Ghi nhầm? Hoàn tác'), findsNothing);
        expect(find.text('Chờ đồng bộ khi có mạng'), findsNothing);
        expect(MedicationTasks.doseRefresh.value, before + 1);
      });
    }

    testWidgets('chỉ hoàn tác các thuốc đã ghi trong nhóm có một liều bị từ chối', (tester) async {
      final undone = <String>[];
      await tester.pumpWidget(MaterialApp(
        home: S15(
          doses: [for (final name in ['A', 'B', 'C']) _dose(name, Duration.zero)],
          recordTaken: (dose) async {
            if (dose.name == 'B') throw const DoseNotApplied('STALE');
            return true;
          },
          undoTaken: (dose) async => undone.add(dose.name),
        ),
      ));
      await tester.pumpAndSettle();
      expect(find.textContaining('B ·'), findsOneWidget);
      await tester.ensureVisible(find.text('Ghi nhầm? Hoàn tác'));
      await tester.tap(find.text('Ghi nhầm? Hoàn tác'));
      await tester.pumpAndSettle();
      expect(undone, ['A', 'C']);
      expect(find.text('Ghi nhầm? Hoàn tác'), findsNothing);
    });

    testWidgets('ghi liều đúng cữ rồi báo đã lưu', (tester) async {
      TodayDose? recorded;
      final dose = _dose('Insulin', Duration.zero);
      await tester.pumpWidget(MaterialApp(
        home: S15(doses: [dose], recordTaken: (d) async {
          recorded = d;
          return true;
        }),
      ));
      expect(find.text('Đang lưu…'), findsOneWidget);
      await tester.pump();
      expect(recorded?.scheduleId, dose.scheduleId);
      expect(find.text('Đã lưu'), findsOneWidget);
      expect(find.text(dose.time), findsWidgets);
      expect(find.text('Đã ghi nhận 1 liều'), findsOneWidget);
      expect(find.text('Insulin'), findsOneWidget); // the name is shown once, in the dose details
    });

    testWidgets('offline thì nói rõ là sẽ tự đồng bộ', (tester) async {
      await tester.pumpWidget(MaterialApp(
        home: S15(doses: [_dose('Insulin', Duration.zero)], recordTaken: (_) async => false),
      ));
      await tester.pump();
      expect(find.text('Chờ đồng bộ khi có mạng'), findsOneWidget);
    });

    testWidgets('bỏ qua liều gọi recordSkipped', (tester) async {
      TodayDose? skipped;
      final dose = _dose('Insulin', Duration.zero);
      await tester.pumpWidget(MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
              builder: (_) => S15(
                doses: [dose],
                recordTaken: (_) async => true,
                recordSkipped: (d) async => skipped = d,
              ),
            )),
            child: const Text('open'),
          ),
        ),
      ));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Bỏ qua liều này'));
      await tester.tap(find.text('Bỏ qua liều này'));
      await tester.pumpAndSettle();
      expect(skipped?.scheduleId, dose.scheduleId);
      expect(find.byType(S15), findsNothing);
    });
  });

  group('Nhóm cùng giờ & hoàn tác', () {
    testWidgets('hai thuốc cùng giờ còn chờ → đầu nhóm "Uống cả 2", giờ in một lần', (tester) async {
      if (DateTime.now().hour < 1) return;
      final a = _dose('Insulin', const Duration(minutes: -5));
      final b = _dose('Metformin', const Duration(minutes: -5));
      await tester.pumpWidget(MaterialApp(home: S14(loadDoses: () async => [a, b])));
      await tester.pump();
      await tester.pump();
      expect(find.text('Uống cả 2'), findsOneWidget);
      expect(find.text('Cần uống ngay'), findsOneWidget);
      expect(find.text('Giờ hẹn ${a.time}'), findsOneWidget);
      expect(find.text(Slot.of(a.time).label), findsOneWidget);
    });

    testWidgets('chỉ một thuốc còn chờ trong nhóm → không có nút gộp', (tester) async {
      if (DateTime.now().hour < 1) return;
      await tester.pumpWidget(MaterialApp(
        home: S14(loadDoses: () async => [
          _dose('Insulin', const Duration(minutes: -5)),
          _dose('Metformin', const Duration(minutes: -5), status: 'TAKEN', takenAt: DateTime.now().toUtc().toIso8601String()),
        ]),
      ));
      await tester.pump();
      await tester.pump();
      expect(find.textContaining('Uống cả'), findsNothing);
    });

    testWidgets('S15 nhiều liều: ghi từng liều, không cho bỏ qua cả nhóm', (tester) async {
      final recorded = <String>[];
      final doses = [_dose('Insulin', Duration.zero), _dose('Metformin', Duration.zero)];
      await tester.pumpWidget(MaterialApp(
        home: S15(doses: doses, recordTaken: (d) async {
          recorded.add(d.name);
          return true;
        }),
      ));
      await tester.pump();
      expect(recorded, ['Insulin', 'Metformin']);
      expect(find.text('Đã ghi nhận 2 liều'), findsOneWidget);
      expect(find.text('Ghi nhầm? Hoàn tác'), findsOneWidget);
      expect(find.text('Bỏ qua liều này'), findsNothing);
    });

    testWidgets('Hoàn tác trả mọi liều vừa ghi về chưa uống rồi đóng', (tester) async {
      final undone = <String>[];
      final doses = [_dose('Insulin', Duration.zero), _dose('Metformin', Duration.zero)];
      await tester.pumpWidget(MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
              builder: (_) => S15(
                doses: doses,
                recordTaken: (_) async => true,
                undoTaken: (d) async => undone.add(d.name),
              ),
            )),
            child: const Text('open'),
          ),
        ),
      ));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Ghi nhầm? Hoàn tác'));
      await tester.tap(find.text('Ghi nhầm? Hoàn tác'));
      await tester.pumpAndSettle();
      expect(undone, ['Insulin', 'Metformin']);
      expect(find.byType(S15), findsNothing);
    });

    testWidgets('Hoàn tác lỗi mạng thì ở lại sheet', (tester) async {
      await tester.pumpWidget(MaterialApp(
        home: S15(
          doses: [_dose('Insulin', Duration.zero)],
          recordTaken: (_) async => true,
          undoTaken: (_) async => throw Exception('offline'),
        ),
      ));
      await tester.pump();
      await tester.ensureVisible(find.text('Ghi nhầm? Hoàn tác'));
      await tester.tap(find.text('Ghi nhầm? Hoàn tác'));
      await tester.pump();
      await tester.pump();
      expect(find.byType(S15), findsOneWidget);
      expect(find.text('Ghi nhầm? Hoàn tác'), findsOneWidget);
    });
  });
}
