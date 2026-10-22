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
}
