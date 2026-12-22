// Lịch nhắc theo bữa ăn (họp review 06/10, mục 3): giờ ăn, giờ cữ suy ra, kiểm giờ ăn hợp lệ.
import 'package:drfamilyoi_mobile_pharmacist/features/rx/meal_schedule.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('MealTimes', () {
    test('chưa có dòng health_profiles: giờ ăn mặc định 07:00 / 11:30 / 18:30', () {
      expect(MealTimes.fromRow(null), MealTimes.defaults);
      expect(MealTimes.defaults.breakfast, '07:00');
      expect(MealTimes.defaults.lunch, '11:30');
      expect(MealTimes.defaults.dinner, '18:30');
    });

    test('đọc giờ Postgres có giây, ô trống lấy mặc định', () {
      final t = MealTimes.fromRow({'breakfast_time': '06:45:00', 'lunch_time': null, 'dinner_time': '19:00:00'});
      expect(t.breakfast, '06:45');
      expect(t.lunch, '11:30');
      expect(t.dinner, '19:00');
      expect(t.of(Meal.dinner), '19:00');
    });
  });

  test('thuốc theo toa: khung giờ từng buổi', () {
    expect(mealWindowError(Meal.breakfast, '10:00'), isNull);
    expect(mealWindowError(Meal.breakfast, '10:01'), isNotNull);
    expect(mealWindowError(Meal.lunch, '10:00'), isNotNull); // của buổi sáng
    expect(mealWindowError(Meal.lunch, '15:00'), isNull);
    expect(mealWindowError(Meal.lunch, '15:30'), isNotNull);
    expect(mealWindowError(Meal.dinner, '15:00'), isNotNull);
    expect(mealWindowError(Meal.dinner, '21:00'), isNull);
    expect(mealSlotTime(Meal.lunch, const MealTimes('07:00', '14:45', '18:30'), 30), '15:00');
    expect(mealSlotTime(Meal.breakfast, const MealTimes('01:00', '11:30', '18:30'), -30), '04:00');
    // Sau → trước ăn (−60) và không quấn qua nửa đêm.
    expect(shiftInMeal(Meal.breakfast, '07:30', -60), '06:30');
    expect(shiftInMeal(Meal.dinner, '23:50', 60), '23:59');
    // Giờ ăn là mốc: sáng 07:00 → 06:00 thì cữ đã chỉnh 08:15 thành 07:15 (giữ +75 phút).
    final shift = mealShift(Meal.breakfast, MealTimes.defaults, const MealTimes('06:00', '11:30', '18:30'));
    expect(shiftInMeal(Meal.breakfast, '08:15', shift), '07:15');
  });

  test('203: cữ tự chọn phải đúng phía giờ ăn và không lấn sang buổi khác', () {
    const t = MealTimes.defaults;
    const m = Meal.breakfast;
    expect(mealSlotError(m, '07:00', t, -30), isNotNull);
    expect(mealSlotError(m, '07:00', t, 30), isNotNull);
    expect(mealSlotError(m, '07:00', t, 0), isNull);
    expect(mealSlotError(m, '06:59', t, 30), isNotNull);
    expect(mealSlotError(m, '07:01', t, -30), isNotNull);
    expect(adjustedMealSlot(m, '08:15', -60, t, -30), '06:30');
    expect(adjustedMealSlot(m, '05:30', 60, t, 30), '07:30');
    expect(adjustedMealSlot(m, '10:00', 120, const MealTimes('09:00', '11:30', '18:30'), 30), '10:00');
  });

  group('giờ cữ theo bữa', () {
    test('sau ăn +30, trước ăn −30, trong khi ăn đúng giờ ăn', () {
      expect(mealSlotTime(Meal.breakfast, MealTimes.defaults, 30), '07:30');
      expect(mealSlotTime(Meal.dinner, MealTimes.defaults, -30), '18:00');
      expect(mealSlotTime(Meal.lunch, MealTimes.defaults, 0), '11:30');
    });

    test('chỉ ba lựa chọn bữa ăn có độ lệch; trước khi ngủ, không phụ thuộc bữa là giờ tự chọn', () {
      expect(mealOffsetFor('Trước ăn'), -30);
      expect(mealOffsetFor('Trong khi ăn'), 0);
      expect(mealOffsetFor('Sau ăn'), 30);
      expect(mealOffsetFor('Trước khi ngủ'), isNull);
      expect(mealOffsetFor('Không phụ thuộc bữa ăn'), isNull);
    });

    test('số lần mỗi ngày → bữa mặc định', () {
      expect(defaultMeals(1), [Meal.breakfast]);
      expect(defaultMeals(2), [Meal.breakfast, Meal.dinner]);
      expect(defaultMeals(3), [Meal.breakfast, Meal.lunch, Meal.dinner]);
      expect(defaultMeals(5), [Meal.breakfast, Meal.lunch, Meal.dinner]);
    });

    test('mã bữa khớp cột medication_schedules.meal', () {
      expect(Meal.fromCode('LUNCH'), Meal.lunch);
      expect(Meal.fromCode(null), isNull);
      expect(Meal.fromCode('SNACK'), isNull);
      expect(Meal.values.map((m) => m.code), ['BREAKFAST', 'LUNCH', 'DINNER']);
      expect(Meal.values.map((m) => m.label), ['Sáng', 'Trưa', 'Tối']);
    });
  });

  group('validateMealTimes (cùng luật với set_meal_times của 081)', () {
    test('mặc định hợp lệ', () {
      expect(validateMealTimes(MealTimes.defaults), isNull);
    });

    test('sai thứ tự hoặc cách nhau dưới 90 phút', () {
      expect(validateMealTimes(const MealTimes('07:30', '08:00', '18:30')), contains('theo thứ tự'));
      expect(validateMealTimes(const MealTimes('12:00', '11:30', '18:30')), contains('theo thứ tự'));
      expect(validateMealTimes(const MealTimes('07:00', '08:30', '10:00')), isNull);
      expect(validateMealTimes(const MealTimes('07:00', '08:29', '18:30')), contains('theo thứ tự'));
    });

    test('ngoài 01:00–23:00: giờ ăn ± 30 sẽ vắt qua nửa đêm', () {
      expect(validateMealTimes(const MealTimes('00:30', '11:30', '18:30')), 'Giờ ăn phải trong khoảng 01:00–23:00.');
      expect(validateMealTimes(const MealTimes('07:00', '11:30', '23:15')), 'Giờ ăn phải trong khoảng 01:00–23:00.');
      expect(validateMealTimes(const MealTimes('01:00', '11:30', '23:00')), isNull);
    });
  });
}
