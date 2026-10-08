import 'package:drfamilyoi_mobile_pharmacist/features/rx/medication_tasks.dart';
import 'package:flutter_test/flutter_test.dart';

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
}
