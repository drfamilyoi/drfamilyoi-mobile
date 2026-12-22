import 'package:supabase_flutter/supabase_flutter.dart';

/// Lịch nhắc theo bữa ăn (họp review 06/10, mục 3; migration 081). Giờ ăn của người dùng nằm ở
/// health_profiles; thuốc MEAL lưu bữa của từng cữ, giờ cữ = giờ ăn + độ lệch của thuốc.
enum Meal {
  breakfast('BREAKFAST', 'Sáng', 'sáng'),
  lunch('LUNCH', 'Trưa', 'trưa'),
  dinner('DINNER', 'Tối', 'tối');

  const Meal(this.code, this.label, this.noun);

  /// Giá trị của medication_schedules.meal.
  final String code;
  final String label;

  /// Trong câu: "sau bữa sáng".
  final String noun;

  static Meal? fromCode(String? code) {
    for (final m in values) {
      if (m.code == code) return m;
    }
    return null;
  }
}

/// Giờ ăn 'HH:mm'.
class MealTimes {
  final String breakfast, lunch, dinner;
  const MealTimes(this.breakfast, this.lunch, this.dinner);

  static const defaults = MealTimes('07:00', '11:30', '18:30');

  /// Dòng health_profiles (null = người dùng chưa có dòng nào). Postgres trả '07:00:00'.
  factory MealTimes.fromRow(Map<String, dynamic>? row) {
    String pick(String key, String fallback) {
      final v = row?[key]?.toString();
      return v == null || v.length < 5 ? fallback : v.substring(0, 5);
    }

    return MealTimes(pick('breakfast_time', defaults.breakfast), pick('lunch_time', defaults.lunch),
        pick('dinner_time', defaults.dinner));
  }

  String of(Meal m) => switch (m) { Meal.breakfast => breakfast, Meal.lunch => lunch, Meal.dinner => dinner };

  @override
  bool operator ==(Object other) =>
      other is MealTimes && other.breakfast == breakfast && other.lunch == lunch && other.dinner == dinner;

  @override
  int get hashCode => Object.hash(breakfast, lunch, dinner);

  @override
  String toString() => '$breakfast · $lunch · $dinner';
}

/// Lệch bao nhiêu phút so với bữa ăn. Trước khi ngủ / không phụ thuộc bữa ăn: null — chỉ giờ tự chọn.
int? mealOffsetFor(String mealTiming) => switch (mealTiming) {
      'Trước ăn' => -30,
      'Trong khi ăn' => 0,
      'Sau ăn' => 30,
      _ => null,
    };

List<Meal> defaultMeals(int dosesPerDay) => switch (dosesPerDay) {
      1 => const [Meal.breakfast],
      2 => const [Meal.breakfast, Meal.dinner],
      _ => Meal.values,
    };

int _minutes(String hhmm) {
  final p = hhmm.split(':');
  return (int.tryParse(p[0]) ?? 0) * 60 + (p.length > 1 ? int.tryParse(p[1]) ?? 0 : 0);
}

String _hhmm(int minutes) {
  final m = minutes % (24 * 60);
  return '${(m ~/ 60).toString().padLeft(2, '0')}:${(m % 60).toString().padLeft(2, '0')}';
}

String mealSlotTime(Meal meal, MealTimes times, int offset) => shiftInMeal(meal, times.of(meal), offset);

/// Giờ cữ theo bữa, sắp theo giờ, bữa đi cặp. Giờ ăn đã đúng thứ tự (validateMealTimes) nên thứ tự
/// bữa cũng là thứ tự giờ.
({List<String> times, List<Meal> meals}) slotsForMeals(Set<Meal> meals, MealTimes times, int offset) {
  final sorted = [...meals]..sort((a, b) => a.index.compareTo(b.index));
  return (times: [for (final m in sorted) mealSlotTime(m, times, offset)], meals: sorted);
}

/// Cùng khung với private.meal_slot_time (203). Các khung không chồng nhau.
const _mealLatest = {Meal.breakfast: 10 * 60, Meal.lunch: 15 * 60, Meal.dinner: 24 * 60 - 1};

({int from, int to}) _window(Meal m) =>
    (from: m == Meal.breakfast ? 4 * 60 : _mealLatest[Meal.values[m.index - 1]]! + 1, to: _mealLatest[m]!);

/// Null = giờ hợp lệ cho buổi đó.
String? mealWindowError(Meal m, String hhmm) {
  final w = _window(m), t = _minutes(hhmm);
  if (t >= w.from && t <= w.to) return null;
  return m == Meal.breakfast
      ? 'Cữ sáng phải trong khoảng ${_hhmm(w.from)}–${_hhmm(w.to)}.'
      : 'Cữ ${m.noun} phải sau ${_hhmm(w.from - 1)} và không muộn hơn ${_hhmm(w.to)}.';
}

/// Dời giờ theo số phút (đổi trước ăn ↔ sau ăn), vẫn trong khung của buổi.
String shiftInMeal(Meal m, String hhmm, int minutes) {
  final w = _window(m);
  return _hhmm((_minutes(hhmm) + minutes).clamp(w.from, w.to)); // clamp trước khi quấn qua nửa đêm
}

/// Giờ ăn của bữa [m] dời bao nhiêu phút từ [from] sang [to] — cữ đã chỉnh dời cùng khoảng (202).
int mealShift(Meal m, MealTimes from, MealTimes to) => _minutes(to.of(m)) - _minutes(from.of(m));

/// Giữ đúng phía của giờ ăn ngay cả khi người dùng tự chọn giờ trong buổi.
String? mealSlotError(Meal m, String time, MealTimes times, int offset) {
  final window = mealWindowError(m, time);
  if (window != null) return window;
  final anchor = times.of(m);
  if (_minutes(time).compareTo(_minutes(anchor)) == offset.sign) return null;
  final relation = offset < 0 ? 'trước' : offset > 0 ? 'sau' : 'đúng';
  return 'Cữ ${m.noun} phải $relation giờ ăn $anchor. Hãy kiểm tra giờ uống và giờ ăn.';
}

/// Khi đổi trước/sau ăn, giữ độ chỉnh tay nếu còn hợp lệ. Nếu vượt qua
/// giờ ăn, dùng giờ gợi ý của lựa chọn mới. Lúc lưu vẫn kiểm tra cả khung.
String adjustedMealSlot(Meal m, String time, int shift, MealTimes times, int offset) {
  final shifted = shiftInMeal(m, time, shift);
  return mealSlotError(m, shifted, times, offset) == null ? shifted : mealSlotTime(m, times, offset);
}

String? mealScheduleError(({List<String> times, List<Meal> meals}) slots, MealTimes times, int offset) {
  for (var i = 0; i < slots.meals.length; i++) {
    final error = mealSlotError(slots.meals[i], slots.times[i], times, offset);
    if (error != null) return error;
  }
  return null;
}

/// Cùng luật với set_meal_times (081): 01:00–23:00 để giờ ăn ± 30 không vắt qua nửa đêm, đúng thứ
/// tự và cách nhau ≥ 90 phút để các cữ không đổi chỗ cho nhau.
String? validateMealTimes(MealTimes t) {
  final b = _minutes(t.breakfast), l = _minutes(t.lunch), d = _minutes(t.dinner);
  if (b < 60 || d > 23 * 60) return 'Giờ ăn phải trong khoảng 01:00–23:00.';
  if (l - b < 90 || d - l < 90) {
    return 'Giờ ăn phải theo thứ tự sáng → trưa → tối, cách nhau ít nhất 1 tiếng 30 phút.';
  }
  return null;
}

SupabaseClient get _db => Supabase.instance.client;

/// [patientId]: giờ ăn của thành viên khi chủ nhóm xếp lịch hộ (096); hồ sơ chỉ own-row nên qua hàm riêng.
Future<MealTimes> loadMealTimes({String? patientId}) async {
  if (patientId != null) {
    final row = await _db.rpc('member_meal_times', params: {'p_member': patientId});
    return MealTimes.fromRow(row == null ? null : Map<String, dynamic>.from(row as Map));
  }
  final uid = _db.auth.currentUser?.id;
  if (uid == null) return MealTimes.defaults;
  final row = await _db
      .from('health_profiles')
      .select('breakfast_time, lunch_time, dinner_time')
      .eq('user_id', uid)
      .maybeSingle();
  return MealTimes.fromRow(row);
}

typedef MealTimeChange = ({MealTimes from, MealTimes to});

class MealTimeConflict implements Exception {
  const MealTimeConflict();
}

/// Lưu giờ ăn và dời mọi cữ theo bữa trong cùng giao dịch (203).
Future<int> saveMealTimes(MealTimes t) async {
  try {
    return await _db.rpc<int>('set_meal_times', params: {
      'p_breakfast': t.breakfast,
      'p_lunch': t.lunch,
      'p_dinner': t.dinner,
    });
  } on PostgrestException catch (e) {
    if (e.message == 'MEAL_SLOT_CONFLICT') throw const MealTimeConflict();
    rethrow;
  }
}
