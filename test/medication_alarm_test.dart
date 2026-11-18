import 'dart:convert';

import 'package:drfamilyoi_mobile_pharmacist/features/rx/medication_tasks.dart';
import 'package:drfamilyoi_mobile_pharmacist/mode_switch.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  group('parsePayload', () {
    test('payload mới mang scheduleId và giờ của cữ', () {
      final d = MedicationTasks.parsePayload(
          'dose_42__Metformin%20500mg__11111111-1111-1111-1111-111111111111__60__22222222-2222-2222-2222-222222222222__19:00');
      expect(d.planId, '11111111-1111-1111-1111-111111111111');
      expect(d.stock, 60);
      expect(d.scheduleId, '22222222-2222-2222-2222-222222222222');
      expect(d.time, '19:00');
    });

    test('payload cũ (trước bản này) vẫn đọc được, chỉ thiếu cữ', () {
      final d = MedicationTasks.parsePayload('dose_42__Metformin__plan-x__30');
      expect(d.planId, 'plan-x');
      expect(d.stock, 30);
      expect(d.scheduleId, '');
      expect(d.time, '');
    });

    test('chuông thử không có plan', () {
      final d = MedicationTasks.parsePayload('dose_42__Thu%E1%BB%91c');
      expect(d.planId, '');
      expect(d.scheduleId, '');
    });
  });

  group('doseDate', () {
    test('bấm sau giờ hẹn trong ngày → hôm nay', () {
      expect(MedicationTasks.doseDate('19:00', DateTime(2026, 10, 8, 19, 20)), '2026-10-08');
    });

    test('cữ 23:58 nhắc lại sang 00:03 → vẫn là hôm qua', () {
      expect(MedicationTasks.doseDate('23:58', DateTime(2026, 10, 9, 0, 3)), '2026-10-08');
    });

    test('nhắc trước 5 phút, bấm trước giờ hẹn → hôm nay', () {
      expect(MedicationTasks.doseDate('07:00:00', DateTime(2026, 10, 8, 6, 56)), '2026-10-08');
    });
  });

  group('classifyDose', () {
    // 07:00 giờ Việt Nam = 00:00 UTC.
    DoseOutcome taken(String takenAt) => classifyDose(
        status: 'TAKEN', scheduledDate: '2026-10-08', scheduledTime: '07:00:00', takenAt: takenAt);

    test('uống trong 30 phút → đúng giờ, so theo giờ Việt Nam', () {
      expect(taken('2026-10-08T00:29:00+00:00'), DoseOutcome.onTime);
      expect(taken('2026-10-08T07:30:00+07:00'), DoseOutcome.onTime);
    });

    test('uống sau 30 phút → trễ', () {
      expect(taken('2026-10-08T00:31:00+00:00'), DoseOutcome.late);
    });

    test('chữ thường cũ vẫn đọc đúng', () {
      expect(
          classifyDose(status: 'taken', scheduledDate: '2026-10-08', scheduledTime: '07:00', takenAt: '2026-10-08T01:00:00Z'),
          DoseOutcome.late);
      expect(classifyDose(status: 'missed', scheduledDate: '2026-10-08', scheduledTime: '07:00'), DoseOutcome.missed);
    });

    test('SKIPPED là bỏ qua', () {
      expect(classifyDose(status: 'SKIPPED', scheduledDate: '2026-10-08', scheduledTime: '07:00'), DoseOutcome.skipped);
    });

    test('PENDING: chưa quá 30 phút là chờ, quá rồi là bỏ liều dù job chưa chạy', () {
      DoseOutcome pendingAt(DateTime now) => classifyDose(
          status: 'PENDING', scheduledDate: '2026-10-08', scheduledTime: '07:00', now: now);
      expect(pendingAt(DateTime.utc(2026, 10, 8, 0, 20)), DoseOutcome.upcoming);
      expect(pendingAt(DateTime.utc(2026, 10, 8, 0, 31)), DoseOutcome.missed);
    });
  });

  group('refill reminder', () {
    test('cancel id matches the id checkRefill shows', () {
      expect(MedicationTasks.refillNotifId('plan-x'.hashCode),
          ((('plan-x'.hashCode).abs() % 100000) + 100000) % 2147483647);
    });
    test('restock above threshold clears, at or below keeps', () {
      expect(MedicationTasks.isRestocked(6), isTrue);
      expect(MedicationTasks.isRestocked(5), isFalse);
      expect(MedicationTasks.isRestocked(0), isFalse);
    });
  });

  group('chuông gộp liều cùng giờ (DFOI-278)', () {
    Future<List<String?>> open(WidgetTester tester, String payload) async {
      final opened = <String?>[];
      await tester.pumpWidget(MaterialApp(
        navigatorKey: rootNavigatorKey,
        onGenerateRoute: (s) {
          opened.add(s.name);
          return MaterialPageRoute<void>(settings: s, builder: (_) => const SizedBox());
        },
      ));
      opened.clear(); // route gốc
      MedicationTasks.openS25Screen('Thuốc', payload);
      await tester.pumpAndSettle();
      MedicationTasks.isS25Open = false;
      return opened;
    }

    testWidgets('nhiều liều mở một S25 liệt kê từng liều (DFOI-312)', (tester) async {
      expect(await open(tester, 'dose_1__A__p1__10__s1__08:00\ndose_2__B__p2__10__s2__08:00'), ['s25']);
    });

    testWidgets('một liều vẫn mở S25', (tester) async {
      expect(await open(tester, 'dose_1__A__p1__10__s1__08:00'), ['s25']);
    });
  });

  group('hàng đợi offline (DFOI-53)', () {
    const key = 'offline_rx_actions';
    const uuidA = '11111111-1111-1111-1111-111111111111';
    const uuidB = '22222222-2222-2222-2222-222222222222';

    test('liều bấm "đã uống" trong lúc đang đồng bộ không bị mất', () async {
      // Không có Supabase trong test: mọi lần ghi đều lỗi, như lúc mất mạng.
      SharedPreferences.setMockInitialValues({
        key: [jsonEncode({'doseId': uuidA, 'action': 'taken'})],
      });
      final sync = MedicationTasks.syncOfflineData();
      await MedicationTasks.markDoseTaken(uuidB, '', 'B', 1);
      await sync;

      final queue = (await SharedPreferences.getInstance()).getStringList(key)!;
      expect(queue.map((a) => jsonDecode(a)['doseId']), unorderedEquals([uuidA, uuidB]));
    });
  });

  group('lịch theo bữa ăn (081)', () {
    test('giờ và bữa của từng cữ sắp theo giờ, vẫn đi cặp với nhau', () {
      final s = MedicationTasks.planSlots([
        {'reminder_time': '19:00:00', 'meal': 'DINNER'},
        {'reminder_time': '07:30:00', 'meal': 'BREAKFAST'},
        {'reminder_time': '12:00:00', 'meal': null},
      ]);
      expect(s.times, ['07:30', '12:00', '19:00']);
      expect(s.meals, ['BREAKFAST', null, 'DINNER']);
    });

    test('cữ đã uống / bỏ qua hôm nay hẹn từ ngày mai, không reo lại', () {
      final now = DateTime(2026, 10, 26, 7, 40);
      expect(MedicationTasks.slotStart(null, now, handledToday: true), DateTime(2026, 10, 27));
      expect(MedicationTasks.slotStart(DateTime(2026, 10, 20), now, handledToday: true), DateTime(2026, 10, 27));
      // Chưa uống: giữ ngày bắt đầu của thuốc như cũ.
      expect(MedicationTasks.slotStart(null, now, handledToday: false), isNull);
      expect(MedicationTasks.slotStart(DateTime(2026, 10, 20), now, handledToday: false), DateTime(2026, 10, 20));
      // Thuốc bắt đầu sau hôm nay: ngày bắt đầu đã muộn hơn ngày mai thì giữ nguyên.
      expect(MedicationTasks.slotStart(DateTime(2026, 10, 30), now, handledToday: true), DateTime(2026, 10, 30));
    });

    test('giờ đã chọn hiện HH:MM, không có giây (Fu 18/11)', () {
      expect(MedicationTasks.hhmm('08:00:00'), '08:00');
      expect(MedicationTasks.hhmm('7:05:00'), '7:05');
      expect(MedicationTasks.hhmm('20:30'), '20:30');
    });

    test('thuốc không có cữ nào', () {
      final s = MedicationTasks.planSlots(const []);
      expect(s.times, isEmpty);
      expect(s.meals, isEmpty);
    });
  });
}
