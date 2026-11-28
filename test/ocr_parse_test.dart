// OCR toa thuốc: tách chữ ML Kit đọc được thành từng thuốc cho S22.
import 'package:drfamilyoi_mobile_pharmacist/features/rx/ocr_service.dart';
import 'package:flutter/painting.dart' show Rect;
import 'package:flutter_test/flutter_test.dart';

const _rx = '''
BỆNH VIỆN CHỢ RẪY
Họ tên: Nguyễn Văn A
Chẩn đoán: Tăng huyết áp, ĐTĐ type 2
1. Amlodipin 5mg x 30 viên
Sáng 1 viên sau ăn
2) Metformin 500mg SL: 60 viên
Ngày uống 2 lần, mỗi lần 1 viên, trước ăn
Uống trong 30 ngày
Tái khám ngày 21 tháng 10 lúc 10g30
''';

void main() {
  test('mỗi thuốc một dòng: bỏ số thứ tự và số lượng, liều mỗi lần lấy từ dòng hướng dẫn', () {
    final drugs = parsePrescription(_rx);
    expect(drugs.map((d) => d.name), ['Amlodipin 5mg', 'Metformin 500mg']);
    expect(drugs.map((d) => d.dosage), ['1 viên', '1 viên']);
    expect(drugs.map((d) => mealTimingOf(d.instructions)), ['Sau ăn', 'Trước ăn']);
    expect(drugs.map((d) => d.durationDays), [30, 30]);
    expect(drugs.map((d) => d.durationInferred), [true, false]);
    expect(drugs.every((d) => !d.isLowConfidence), isTrue);
  });

  test('tính thời hạn từ số viên, giữ thời hạn đã ghi và để trống khi chưa chắc', () {
    final drugs = parsePrescription('''
1. Thuốc A 5mg SL: 30 viên
Uống Sáng: 1 Chiều 1
2. Thuốc B 5mg
SL: 30 viên
Ngày 2 lần, mỗi lần 1,5 viên
3. Thuốc C 5mg x 30 viên
Ngày 2 lần, mỗi lần 1 viên
Uống trong 7 ngày
4. Thuốc D 5mg x 31 viên
Sáng 1 viên, tối 1 viên
5. Thuốc E 5mg x 30 viên
Sáng 1 viên, tối 2 viên
6. Thuốc F 5mg x 30 viên
Uống 1 viên khi cần
7. Thuốc G 5mg x 2 hộp
Sáng 1 viên
8. Thuốc H 5mg x 30 viên
Uống 3 viên mỗi ngày
''');
    expect(drugs.map((d) => d.durationDays), [15, 10, 7, null, null, null, null, 10]);
    expect(drugs.take(3).map((d) => d.durationInferred), [true, true, false]);
    expect(drugs.first.dosage, '1 viên');
    expect(drugs.last.dosage, isEmpty);
    expect(ocrScheduleArgs(drugs.first.instructions), {'schedule_mode': 'CUSTOM', 'doses_per_day': 2});
  });

  test('dòng hướng dẫn và giờ "10g30" không thành thuốc', () {
    final names = parsePrescription(_rx).map((d) => d.name.toLowerCase());
    expect(names.any((n) => n.contains('sáng') || n.contains('tái khám') || n.contains('uống')), isFalse);
  });

  test('thuốc không có hướng dẫn: liều để trống, độ tin cậy thấp để người dùng kiểm', () {
    final d = parsePrescription('Insulin Mixtard 30/70 100UI/ml').single;
    expect(d.name, 'Insulin Mixtard 30/70 100UI/ml');
    expect(d.dosage, '');
    expect(d.isLowConfidence, isTrue);
  });

  test('không nhận ra thuốc nào: rỗng, để S21 hiện màn dự phòng thay vì bịa một thuốc (DFOI-313)', () {
    expect(parsePrescription('Phòng khám An Khang\nHẹn tái khám'), isEmpty);
  });

  // Toa BHYT Hoàn Mỹ (ảnh thật 22/10): bảng hai cột sau khi ghép hàng, lỗi OCR giữ nguyên.
  const bhyt = '''
Thuốc điều trị:
1. Eperison (Savi Eperisone S0) S0 mg 20 Viên Uống
Ngày 2 lần: Sáng: I Viên; Chiều: 1 Viên; Ghi chú: 10 ngày
2 Meza-Calci D3 (Calci carbonat + Vitamin D3 ) 750 mg + 200 IU 20 Viên Uống
Ngày 2 lần: Sáng: 1 Viên; Chiều: 1 Viên; Ghi chú: 10 ngày
3. Meloxicam (Melobic ODT 7.5) 7,5 mg 20 Viên Uống
Ngày 2 lần: Sáng: 1 Viên; Chiều: 1 Viên; Ghi chú: sau ăn 10 ngày
* Lời dặn:
Địa chỉ liên hệ: Xã Bình Phục, Huyện Thăng Bình
''';

  test('toa BHYT: đủ 3 thuốc, sửa S0→50, bỏ số lượng, không dính địa chỉ', () {
    final drugs = parsePrescription(bhyt);
    expect(drugs.map((d) => d.name), [
      'Eperison (Savi Eperisone 50) 50 mg',
      'Meza-Calci D3 (Calci carbonat + Vitamin D3 ) 750 mg + 200 IU',
      'Meloxicam (Melobic ODT 7.5) 7,5 mg',
    ]);
    expect(drugs.map((d) => d.dosage), ['1 viên', '1 viên', '1 viên']);
    expect(drugs.map((d) => d.durationDays), [10, 10, 10]);
    expect(mealTimingOf(drugs.last.instructions), 'Sau ăn');
    expect(drugs.any((d) => d.instructions.contains('Địa chỉ')), isFalse);
  });

  // Toa YHCT (ảnh thật 22/10): thuốc không ghi hàm lượng, liều viết tắt "1v x 2 lần".
  const yhct = '''
1. Seotolac( Shunorac) 200mg (H/100v) 60 Viên
1v x 2 lần / ngày ( sau ăn)
2. Độc hoạt TKS viên (Lọ/100v) 2 Hộp
3v x 3 lần/ ngày (sau ăn)
7. Cồn xoa bóp Viện 1 Chai
xoa lưng đau
''';

  test('toa YHCT: dòng đánh số là thuốc dù không có hàm lượng, "1v" là 1 viên', () {
    final drugs = parsePrescription(yhct);
    expect(drugs.map((d) => d.name), ['Seotolac( Shunorac) 200mg (H/100v)', 'Độc hoạt TKS viên (Lọ/100v)', 'Cồn xoa bóp Viện']);
    expect(drugs.map((d) => d.dosage), ['1 viên', '3 viên', '']);
    expect(drugs.map((d) => mealTimingOf(d.instructions)), ['Sau ăn', 'Sau ăn', null]);
  });

  test('ghép lại từng hàng của bảng theo toạ độ dòng chữ', () {
    final text = joinRows([
      (text: '20 Viên Uống', box: const Rect.fromLTWH(300, 102, 80, 20)),
      (text: 'Ngày 2 lần: Sáng: 1 Viên', box: const Rect.fromLTWH(10, 130, 200, 20)),
      (text: '1. Eperison 50 mg', box: const Rect.fromLTWH(10, 100, 150, 20)),
      (text: '10 ngày', box: const Rect.fromLTWH(300, 133, 60, 20)),
    ]);
    expect(text, '1. Eperison 50 mg 20 Viên Uống\nNgày 2 lần: Sáng: 1 Viên 10 ngày');
  });

  test('bữa ăn khớp lựa chọn của S19, không đoán', () {
    expect(mealTimingOf('Sau ăn'), 'Sau ăn');
    expect(mealTimingOf('tối, trước khi ngủ'), 'Trước khi ngủ');
    expect(mealTimingOf('tăng liều gấp đôi'), isNull);
  });
}
