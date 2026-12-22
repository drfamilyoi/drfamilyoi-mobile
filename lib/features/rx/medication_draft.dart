import 'drug_suggest.dart' show foldVietnamese;
import 'meal_schedule.dart';
import 'medication_tasks.dart';
import 'ocr_service.dart';

/// Chặn gõ nhầm (100 thay vì 1,0), không phải giới hạn y khoa.
const maxPerDose = {'viên': 10, 'gói': 5, 'ml': 100, 'UI': 300, 'giọt': 50, 'lần': 10};
const minDosesPerDay = 1;
const maxDosesPerDay = 6;

/// Luật kiểm của S19 trước khi lưu một thuốc; S22 lưu cả đơn cũng qua đúng luật này (DFOI-343).
/// Null = hợp lệ, không thì là câu báo cho người dùng.
String? medicationError({
  required String name,
  required num? amount,
  required String unit,
  required bool longTerm,
  required int? days,
  required num? stock,
  required List<String> times,
  required int count,
}) {
  if (name.trim().isEmpty) return 'Vui lòng nhập tên thuốc';
  final max = maxPerDose[unit] ?? 20;
  if (amount == null || amount <= 0 || amount > max) return 'Liều mỗi lần không hợp lệ (lớn hơn 0, tối đa $max $unit)';
  if (!longTerm && days == null) {
    return 'Nhập số ngày uống từ 1 đến ${MedicationTasks.maxDurationDays}, hoặc chọn Dài hạn';
  }
  if (stock == null || stock < 0) return 'Số còn lại không hợp lệ';
  if (times.isEmpty) return 'Vui lòng chọn ít nhất 1 giờ nhắc';
  if (count < minDosesPerDay || count > maxDosesPerDay || times.length > maxDosesPerDay) {
    return 'Tối đa $maxDosesPerDay lần uống/ngày để đảm bảo an toàn y tế';
  }
  return null;
}

/// Một dòng đơn OCR (S22, DFOI-343) thành đúng thứ S19 lưu nếu mở dòng đó rồi bấm lưu ngay: dạng
/// Viên nén, liều và số ngày trên đơn, lịch theo bữa (081) từ dòng hướng dẫn. Thiếu gì thì [missing]
/// nói thiếu gì — S22 không đoán, người dùng bổ sung ở S19.
class OcrDraft {
  static const form = 'Viên nén';
  final String name;
  final Dosage? dose; // null = không đọc được liều viên
  final int? days;
  final String mealTiming;
  final List<Meal> meals; // rỗng = chưa có lịch theo bữa
  final bool longTerm; // user picked "Dài hạn" (long-term) on S22: no day count
  final bool durationInferred;

  /// Total on the prescription in the dose's unit ("9 viên"), null when not printed or in another unit
  /// ("2 hộp"). It becomes the stock and is checked against the course ([course]).
  final num? quantity;

  /// True when [days] was worked out from [quantity] (the prescription gave no day count).
  final bool daysFromQuantity;

  const OcrDraft._(this.name, this.dose, this.days, this.mealTiming, this.meals,
      {this.longTerm = false, this.quantity, this.daysFromQuantity = false, this.durationInferred = false});

  factory OcrDraft.of(OcrDrug d) {
    final m = RegExp(r'^(\d+(?:[.,]\d+)?)\s*([^\s/(,]*)').firstMatch(d.dosage.trim());
    final amount = m == null ? null : parseQty(m.group(1)!);
    // ML Kit hay rớt dấu ("1 vien"). Đơn vị khác viên cần chọn dạng thuốc ở S19.
    final pill = m != null && const {'', 'v', 'vien'}.contains(foldVietnamese(m.group(2)!));
    final args = ocrScheduleArgs(d.instructions);
    final timing = args['meal_timing'] as String? ?? 'Sau ăn'; // mặc định của S19
    final n = args['doses_per_day'] as int?;
    final onPrescription = [
      for (final c in args['alarm_meals'] as List? ?? const []) Meal.fromCode('$c'),
    ].whereType<Meal>().toList();
    final meals = args['schedule_mode'] == 'CUSTOM' || mealOffsetFor(timing) == null
        ? const <Meal>[]
        : onPrescription.isNotEmpty
            ? onPrescription
            : n != null && n <= Meal.values.length
                ? defaultMeals(n)
                : const <Meal>[];
    final dose = amount != null && pill ? Dosage(amount, 'viên', form) : null;
    final unit = foldVietnamese(d.quantityUnit);
    final quantity = d.quantity != null && d.quantity! > 0 && const {'', 'v', 'vien'}.contains(unit) ? d.quantity : null;
    // No day count on the prescription but a quantity that divides exactly ("10 viên", 1 viên × 2 lần):
    // the course is 5 days. A remainder is not guessed: S22 says how many days it covers and asks.
    var days = d.durationDays;
    var fromQuantity = false;
    final perDay = dose == null || meals.isEmpty ? null : dose.amount * meals.length;
    if (days == null && quantity != null && perDay != null && perDay > 0 && d.tabletsPerDay == perDay) {
      final whole = quantity / perDay;
      if (whole == whole.roundToDouble() && whole >= 1 && whole <= MedicationTasks.maxDurationDays) {
        days = whole.toInt();
        fromQuantity = true;
      }
    }
    return OcrDraft._(d.name.trim(), dose, days, timing, meals, quantity: quantity, daysFromQuantity: fromQuantity || d.durationInferred,
        durationInferred: fromQuantity || d.durationInferred);
  }

  bool get hasDuration => longTerm || days != null;

  /// Duration entered on S22 when the prescription does not state one (DFOI-343 on prototype/v2).
  /// The same row under a corrected name (the dictionary spelling picked on S22).
  OcrDraft withName(String value) => OcrDraft._(value.trim(), dose, days, mealTiming, meals,
      longTerm: longTerm, quantity: quantity, daysFromQuantity: daysFromQuantity, durationInferred: durationInferred);

  OcrDraft withDays(int value) => OcrDraft._(name, dose, value, mealTiming, meals, quantity: quantity);
  OcrDraft asLongTerm() => OcrDraft._(name, dose, null, mealTiming, meals, longTerm: true, quantity: quantity);

  /// Doses a day times the amount each time ("1 viên" × Sáng–Tối = 2); null without dose or schedule.
  num? get perDay => dose == null || meals.isEmpty ? null : dose!.amount * meals.length;

  /// Does the quantity on the prescription match the course? Null when there is nothing to compare.
  CourseCheck? get course {
    final q = quantity, p = perDay;
    if (q == null || p == null || p <= 0 || longTerm) return null;
    return CourseCheck(quantity: q, perDose: dose!.amount, dosesPerDay: meals.length, days: days);
  }

  /// Stock to save: the quantity on the prescription when known, else enough for the whole course.
  num? stockFor(int timesPerDay) {
    final amount = dose?.amount;
    if (amount == null || !hasDuration) return null;
    if (quantity != null && !longTerm) return quantity;
    return amount * timesPerDay * (longTerm ? 30 : days!);
  }

  /// What can only be filled in on S19 (dose, schedule). A missing day count is asked on S22 itself.
  String? get blocker => dose == null
      ? 'liều'
      : meals.isEmpty
          ? 'lịch uống'
          : null;

  String? get missing => dose == null
      ? 'liều'
      : !hasDuration
          ? 'số ngày'
          : meals.isEmpty
              ? 'lịch uống'
              : null;

  /// "Sáng – Tối, sau ăn"
  String get schedule => meals.isEmpty ? '' : '${meals.map((m) => m.label).join(' – ')}, ${mealTiming.toLowerCase()}';

  /// "Sáng – Tối, sau ăn · 7 ngày"
  String get summary => [
        if (meals.isNotEmpty) schedule,
        if (longTerm) 'Dài hạn' else if (days != null) '$days ngày',
      ].join(' · ');

  ({List<String> times, List<Meal> meals}) slots(MealTimes t) => slotsForMeals(meals.toSet(), t, mealOffsetFor(mealTiming) ?? 0);

  String? error(MealTimes t) {
    final s = slots(t);
    final timingError = mealScheduleError(s, t, mealOffsetFor(mealTiming) ?? 0);
    if (timingError != null) return timingError;
    final amount = dose?.amount;
    return medicationError(
      name: name,
      amount: amount,
      unit: dose?.unit ?? 'viên',
      longTerm: longTerm,
      days: days,
      // Long-term stock covers 30 days, same as saveMedication; a quantity on the prescription wins.
      stock: stockFor(s.times.length),
      times: s.times,
      count: s.times.length,
    );
  }

  /// The plan this draft becomes once saved, in the shape of [MedicationTasks.fetchMedications] (what S19
  /// opens for editing). [id] is the saved plan's id; null only in tests that fake the save.
  Map<String, dynamic> asPlan(String? id, MealTimes t, {DateTime? today}) {
    final s = slots(t);
    final amount = dose?.amount ?? 0;
    final now = today ?? DateTime.now();
    return {
      'id': ?id,
      'name': name,
      'commercial_drug_id': null,
      'dosage_per_time': dose?.perTime ?? '',
      'amount': amount,
      'unit': dose?.unit ?? 'viên',
      'form': form,
      'doses_per_day': s.times.length,
      'duration_days': longTerm ? null : days,
      'long_term': longTerm,
      'start_date': DateTime(now.year, now.month, now.day),
      'meal_timing': mealTiming,
      'offline_alarm': true,
      'remind_before': false,
      'alarm_times': s.times,
      'schedule_mode': 'MEAL',
      'alarm_meals': [for (final m in s.meals) m.code],
      'stock_quantity': stockFor(s.times.length) ?? amount * s.times.length * (days ?? 0),
      'prescription_locked': true,
    };
  }

  /// Lưu như S19 lưu thuốc mới theo bữa: báo thức sớm tắt, chuông offline bật, số còn lại đủ cả liệu trình.
  /// Returns the saved plan ([asPlan]) so S22 can reopen it on S19 for editing.
  /// [patientId]: thành viên khi chủ nhóm quét đơn hộ; null = của chính mình. Chuông chỉ hẹn trên máy người uống.
  Future<Map<String, dynamic>> save(MealTimes t, {String? patientId}) async {
    final s = slots(t);
    final row = await MedicationTasks.saveMedication(
      name: name,
      form: form,
      dosagePerTime: dose!.perTime,
      dosesPerDay: s.times.length,
      alarmTimes: s.times,
      durationDays: days ?? 0, // ignored when long-term, same as S19
      longTerm: longTerm,
      mealTiming: mealTiming,
      remindBefore: false,
      offlineAlarm: true,
      scheduleMode: 'MEAL',
      mealOffsetMinutes: mealOffsetFor(mealTiming),
      slotMeals: s.meals,
      stockQuantity: quantity != null && !longTerm ? quantity : null,
      patientId: patientId,
      prescriptionLocked: true,
    );
    return {...asPlan('${row['id']}', t), 'schedule_slots': row['schedule_slots']};
  }
}

/// The prescription's total against the schedule (Fu 18/11): 9 viên at 1 viên × 2 lần a day covers
/// 4 full days and one dose of day 5, so a 5-day course is 1 viên short and a 4-day one leaves 1 over.
class CourseCheck {
  final num quantity;
  final num perDose;
  final int dosesPerDay;

  /// The course length chosen or printed; null = not chosen yet.
  final int? days;

  const CourseCheck({required this.quantity, required this.perDose, required this.dosesPerDay, this.days});

  num get perDay => perDose * dosesPerDay;

  /// Full days the quantity covers.
  int get fullDays => (quantity / perDay + 1e-9).floor();

  /// Pills left after [fullDays]: not enough for another full day.
  num get leftover => _round(quantity - fullDays * perDay);

  /// quantity − what the course needs; negative = short. Null when [days] is unknown.
  num? get balance => days == null ? null : _round(quantity - perDay * days!);

  bool get ok => balance == 0 || (days == null && leftover == 0);

  /// Short sentence for the S22 card; null when the quantity matches the course.
  String? get message {
    final q = '${fmtQty(quantity)} viên', rate = '${fmtQty(perDay)} viên/ngày';
    final b = balance;
    if (b == null) {
      if (leftover == 0) return null;
      final dosesLastDay = (leftover / perDose + 1e-9).floor();
      return 'Đơn kê $q, uống $rate: đủ $fullDays ngày, dư ${fmtQty(leftover)} viên '
          '(ngày ${fullDays + 1} chỉ đủ $dosesLastDay/$dosesPerDay cữ).';
    }
    if (b == 0) return null;
    if (b < 0) {
      final shortDay = fullDays + 1;
      return 'Thiếu ${fmtQty(-b)} viên: đơn kê $q, $days ngày × $rate cần ${fmtQty(perDay * days!)} viên — '
          '${shortDay <= days! ? 'từ ngày $shortDay không đủ thuốc' : 'ngày cuối không đủ'}. Mua thêm hoặc đổi số ngày.';
    }
    return 'Dư ${fmtQty(b)} viên sau $days ngày (đơn kê $q, cần ${fmtQty(perDay * days!)} viên). Kiểm tra lại số ngày.';
  }

  static num _round(num n) {
    final r = (n * 100).round() / 100;
    return r == r.roundToDouble() ? r.toInt() : r;
  }
}
