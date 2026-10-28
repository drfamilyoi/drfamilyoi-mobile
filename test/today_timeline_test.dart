import 'package:drfamilyoi_mobile_pharmacist/features/ai/medication_check.dart';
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
      final now = DateTime.now();
      if (now.hour < 3 || now.hour >= 20) return; // cần chỗ trong ngày cho cả ba cữ
      await tester.pumpWidget(MaterialApp(
        home: S14(loadDoses: () async => [
          _dose('Amlodipine', const Duration(hours: -2), status: 'TAKEN', takenAt: DateTime.now().toUtc().toIso8601String()),
          _dose('Insulin', const Duration(minutes: -5)),
          _dose('Atorvastatin', const Duration(hours: 3)),
        ]),
      ));
      await tester.pump();
      await tester.pump();

      // Amlodipine (đã uống) ở một buổi đã xong thì buổi đó gọn một dòng (DFOI-319), còn không thì hiện dòng.
      final amlodipineShown = find.text('Amlodipine').evaluate().isNotEmpty;
      expect(amlodipineShown || find.textContaining('đã uống đủ 1 liều').evaluate().isNotEmpty, isTrue);
      expect(find.text('Insulin'), findsOneWidget);
      expect(find.text('Atorvastatin'), findsOneWidget);
      expect(find.text('Sắp tới'), findsOneWidget);
      expect(find.text('Đã uống 1/3 liều hôm nay'), findsOneWidget);
      // Không còn dữ liệu mẫu cũ.
      expect(find.text('Metformin 500mg'), findsNothing);
      expect(find.text('Chào bà Lan'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('quá giờ 30 phút mà chưa uống → đỏ, vẫn bấm được', (tester) async {
      if (DateTime.now().hour < 2) return;
      final insulin = _dose('Insulin', const Duration(minutes: -90));
      await tester.pumpWidget(MaterialApp(
        home: S14(loadDoses: () async => [insulin]),
      ));
      await tester.pump();
      await tester.pump();
      expect(find.text('${insulin.time} · 2 viên · sau ăn · quá giờ'), findsOneWidget);
      expect(find.text('Trễ giờ uống'), findsOneWidget);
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
      expect(find.text('Đã ghi nhận liều Insulin'), findsOneWidget);
    });

    testWidgets('offline thì nói rõ là sẽ tự đồng bộ', (tester) async {
      await tester.pumpWidget(MaterialApp(
        home: S15(doses: [_dose('Insulin', Duration.zero)], recordTaken: (_) async => false),
      ));
      await tester.pump();
      expect(find.text('Đã lưu offline · tự động sync'), findsOneWidget);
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
    testWidgets('hai thuốc cùng giờ còn chờ → "Uống cả 2", nhóm theo buổi, giờ ở từng dòng', (tester) async {
      if (DateTime.now().hour < 1) return;
      final a = _dose('Insulin', const Duration(minutes: -5));
      final b = _dose('Metformin', const Duration(minutes: -5));
      await tester.pumpWidget(MaterialApp(home: S14(loadDoses: () async => [a, b])));
      await tester.pump();
      await tester.pump();
      expect(find.text('Uống cả 2 liều ${Slot.of(a.time).label.toLowerCase()}'), findsOneWidget);
      // DFOI-319: tiêu đề là buổi, không còn "Sáng · 08:00" cho từng giờ.
      expect(find.text('${Slot.of(a.time).label} · ${a.time}'), findsNothing);
      expect(find.textContaining('${a.time} · '), findsNWidgets(2));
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
      // DFOI-319: một liều tới giờ vẫn có nút lớn ở khối đầu.
      expect(find.text('Đã uống Insulin'), findsOneWidget);
    });

    testWidgets('S14 lấy xung đột thật từ máy chủ, không có thì không có thẻ', (tester) async {
      const conflict = MedicationConflict(
          type: 'ALLERGY', risk: 'HIGH', drugs: ['Amoxicillin'], about: 'Penicillin', message: 'Amoxicillin: dị ứng Penicillin.');
      await tester.pumpWidget(MaterialApp(
        home: S14(
          loadDoses: () async => [_dose('Amoxicillin', const Duration(hours: 1))],
          checkMedications: () async =>
              const MedicationCheck(risk: 'HIGH', conflicts: [conflict], checked: ['Amoxicillin']),
        ),
      ));
      await tester.pump();
      await tester.pump();
      expect(find.text('Amoxicillin: dị ứng Penicillin.'), findsOneWidget);
    });

    testWidgets('S14 kiểm xung đột lỗi (máy chủ ngủ, mất mạng) thì không hiện gì, không đoán', (tester) async {
      await tester.pumpWidget(MaterialApp(
        home: S14(
          loadDoses: () async => [_dose('Amoxicillin', const Duration(hours: 1))],
          checkMedications: () async => throw Exception('offline'),
        ),
      ));
      await tester.pump();
      await tester.pump();
      expect(find.byKey(const Key('today-conflict')), findsNothing);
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
