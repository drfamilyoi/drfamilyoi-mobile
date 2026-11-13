// DFOI-343: một dòng đơn OCR thành đúng thứ S19 sẽ lưu, cùng luật kiểm của S19.
import 'package:drfamilyoi_mobile_pharmacist/features/rx/meal_schedule.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/rx/medication_draft.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/rx/ocr_service.dart';
import 'package:flutter_test/flutter_test.dart';

OcrDraft _draft(String dosage, String instructions, int? days) => OcrDraft.of(OcrDrug(
    name: 'Amoxicillin 500mg',
    dosage: dosage,
    instructions: instructions,
    confidence: 0.95,
    isLowConfidence: false,
    durationDays: days));

void main() {
  test('đủ liều, số ngày, lịch theo bữa: không thiếu gì, tóm tắt đúng như đơn', () {
    final d = _draft('1 viên', 'Ngày 2 lần, sau ăn', 7);
    expect(d.missing, isNull);
    expect(d.meals, [Meal.breakfast, Meal.dinner]);
    expect(d.summary, 'Sáng – Tối, sau ăn · 7 ngày');
    final s = d.slots(MealTimes.defaults);
    expect(s.times, ['07:30', '19:00']);
    expect(d.error(MealTimes.defaults), isNull);
  });

  test('bữa ghi trên đơn thắng bữa mặc định; chữ mất dấu vẫn là viên', () {
    final d = _draft('1 vien', 'Uống 1 viên/lần, ngày 1 lần, buổi tối, trước ăn', 5);
    expect(d.meals, [Meal.dinner]);
    expect(d.dose!.unit, 'viên');
    expect(d.slots(MealTimes.defaults).times, ['18:00']);
  });

  test('thiếu thì nói thiếu gì, không đoán', () {
    expect(_draft('Xem ảnh', 'Ngày 2 lần', 7).missing, 'liều');
    expect(_draft('5 ml', 'Ngày 2 lần', 7).missing, 'liều'); // dạng khác viên: chọn ở S19
    expect(_draft('1 viên', 'Ngày 2 lần', null).missing, 'số ngày');
    expect(_draft('1 viên', 'Uống khi sốt', 7).missing, 'lịch uống');
    expect(_draft('1 viên', 'Ngày 4 lần', 7).missing, 'lịch uống'); // quá 3 bữa: giờ tự chọn ở S19
    expect(_draft('1 viên', 'Ngày 1 lần, trước khi đi ngủ', 7).missing, 'lịch uống');
  });

  test('luật kiểm của S19: liều quá mức là lỗi', () {
    expect(_draft('20 viên', 'Ngày 2 lần, sau ăn', 7).error(MealTimes.defaults),
        'Liều mỗi lần không hợp lệ (lớn hơn 0, tối đa 10 viên)');
    expect(medicationError(name: ' ', amount: 1, unit: 'viên', longTerm: false, days: 7, stock: 14, times: ['08:00'], count: 1),
        'Vui lòng nhập tên thuốc');
    expect(medicationError(name: 'A', amount: 1, unit: 'viên', longTerm: true, days: null, stock: 30, times: [], count: 0),
        'Vui lòng chọn ít nhất 1 giờ nhắc');
  });

  test('missing day count is filled on S22, not a blocker; dose and schedule still are', () {
    final d = _draft('1 viên', 'Ngày 2 lần, sau ăn', null);
    expect(d.blocker, isNull);
    expect(d.hasDuration, isFalse);
    final seven = d.withDays(7);
    expect(seven.missing, isNull);
    expect(seven.summary, endsWith('7 ngày'));
    expect(seven.error(MealTimes.defaults), isNull);
    final longTerm = d.asLongTerm();
    expect(longTerm.longTerm, isTrue);
    expect(longTerm.days, isNull);
    expect(longTerm.missing, isNull);
    expect(longTerm.summary, endsWith('Dài hạn'));
    expect(longTerm.error(MealTimes.defaults), isNull);
    expect(_draft('Xem ảnh', 'Ngày 2 lần', null).blocker, 'liều');
    expect(_draft('1 viên', 'Uống khi sốt', null).blocker, 'lịch uống');
  });
}
