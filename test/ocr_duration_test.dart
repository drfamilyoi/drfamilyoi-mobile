import 'package:drfamilyoi_mobile_pharmacist/features/rx/ocr_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('parseDurationDays (DFOI-280)', () {
    test('đọc số ngày ghi trên đơn', () {
      expect(parseDurationDays('Uống 1 viên x 2 lần/ngày x 7 ngày'), 7);
      expect(parseDurationDays('Dùng trong 10 ngày, sau ăn'), 10);
      expect(parseDurationDays('x 5ngày'), 5);
      expect(parseDurationDays('Số ngày: 14'), 14);
      expect(parseDurationDays('SỐ NGÀY DÙNG: 21'), 21);
    });

    test('tuần, tháng đổi ra ngày', () {
      expect(parseDurationDays('Uống trong 2 tuần'), 14);
      expect(parseDurationDays('dùng 1 tháng'), 30);
    });

    test('chữ mất dấu của ML Kit', () {
      expect(parseDurationDays('uong 7 ngay'), 7);
      expect(parseDurationDays('2 tuan'), 14);
    });

    test('số lần trong ngày, ngày tháng không phải số ngày uống', () {
      expect(parseDurationDays('Ngày uống 2 lần, mỗi lần 1 viên'), isNull);
      expect(parseDurationDays('2 lần/ngày'), isNull);
      expect(parseDurationDays('1 viên/ngày'), isNull);
      expect(parseDurationDays('uống 1 ngày 2 lần'), isNull);
      expect(parseDurationDays('Hà Nội, ngày 21 tháng 10 năm 2026'), isNull);
      expect(parseDurationDays('Paracetamol 500mg'), isNull);
      expect(parseDurationDays(''), isNull);
    });

    test('ngoài 1–365 thì không điền', () {
      expect(parseDurationDays('0 ngày'), isNull);
      expect(parseDurationDays('400 ngày'), isNull);
      expect(parseDurationDays('1500 ngày'), isNull);
      expect(parseDurationDays('13 tháng'), isNull);
    });
  });

  group('ocrScheduleArgs', () {
    test('số lần/ngày, có dấu và mất dấu; "1 viên/lần" không phải số lần', () {
      expect(ocrScheduleArgs('Ngày uống 2 lần, mỗi lần 1 viên, sau ăn'),
          {'doses_per_day': 2, 'meal_timing': 'Sau ăn'});
      expect(ocrScheduleArgs('Uong 1 vien/lan, ngay 3 lan, truoc an'),
          {'doses_per_day': 3, 'meal_timing': 'Trước ăn'});
      expect(ocrScheduleArgs('1 viên x 2 lần/ngày x 7 ngày')['doses_per_day'], 2);
    });

    test('bữa ghi trên đơn thành lịch theo bữa khi khớp số lần', () {
      expect(ocrScheduleArgs('Uống 1 viên/lần, ngày 1 lần, buổi tối'),
          {'doses_per_day': 1, 'schedule_mode': 'MEAL', 'alarm_meals': ['DINNER']});
      expect(ocrScheduleArgs('Sáng 1 viên, tối 1 viên, sau ăn')['alarm_meals'], ['BREAKFAST', 'DINNER']);
      // Mâu thuẫn: giữ số lần, bỏ bữa.
      expect(ocrScheduleArgs('Ngày 2 lần, buổi sáng'), {'doses_per_day': 2});
    });

    test('"tối đa", trước khi ngủ, chữ lạ', () {
      expect(ocrScheduleArgs('Uống khi sốt, tối đa 4 viên/ngày'), isEmpty);
      expect(ocrScheduleArgs('Uống trước khi đi ngủ'), {'meal_timing': 'Trước khi ngủ'});
      expect(ocrScheduleArgs('tăng liều gấp đôi'), isEmpty);
    });
  });
}
