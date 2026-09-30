import 'package:flutter/foundation.dart';

import 'vital_reading.dart';
import 'vital_reading_repository.dart';

enum VitalPeriod { day, week, month, quarter }

extension VitalPeriodDetails on VitalPeriod {
  String get label => switch (this) {
    VitalPeriod.day => 'Ngày',
    VitalPeriod.week => 'Tuần',
    VitalPeriod.month => 'Tháng',
    VitalPeriod.quarter => 'Quý',
  };

  int get days => switch (this) {
    VitalPeriod.day => 1,
    VitalPeriod.week => 7,
    VitalPeriod.month => 30,
    VitalPeriod.quarter => 90,
  };

  DateTime start(DateTime now) {
    final today = DateTime(now.year, now.month, now.day);
    return today.subtract(Duration(days: days - 1));
  }
}

class VitalsTrackingController extends ChangeNotifier {
  final VitalReadingRepository repository;
  final DateTime Function() now;

  VitalsTrackingController(this.repository, {DateTime Function()? now})
    : now = now ?? DateTime.now;

  VitalMetricType metric = VitalMetricType.bloodPressure;
  VitalPeriod period = VitalPeriod.week;
  DateTime? customFrom;
  DateTime? customTo;
  List<VitalReading> readings = const [];
  bool loading = true;
  bool saving = false;
  String? error;

  Future<void> load() async {
    loading = true;
    error = null;
    notifyListeners();
    try {
      final current = now();
      final from = hasCustomRange ? customFrom! : period.start(current);
      final to = hasCustomRange ? customTo! : current;
      readings = await repository.load(metricType: metric, from: from, to: to);
    } catch (exception) {
      error = _message(exception);
    } finally {
      loading = false;
      notifyListeners();
    }
  }

  Future<void> selectMetric(VitalMetricType value) async {
    if (metric == value) return;
    metric = value;
    await load();
  }

  Future<void> selectPeriod(VitalPeriod value) async {
    if (period == value && !hasCustomRange) return;
    period = value;
    customFrom = null;
    customTo = null;
    await load();
  }

  bool get hasCustomRange => customFrom != null && customTo != null;

  Future<bool> selectCustomRange(DateTime from, DateTime to) async {
    final current = now();
    if (from.isAfter(to)) {
      error = 'Thời điểm bắt đầu phải trước thời điểm kết thúc.';
      notifyListeners();
      return false;
    }
    if (to.isAfter(current)) {
      error = 'Khoảng thời gian không thể kết thúc trong tương lai.';
      notifyListeners();
      return false;
    }
    customFrom = from;
    customTo = to;
    await load();
    return error == null;
  }

  Future<bool> save(VitalReading reading) async {
    final validation = reading.validationError(now: now());
    if (validation != null) {
      error = validation;
      notifyListeners();
      return false;
    }
    saving = true;
    error = null;
    notifyListeners();
    try {
      await repository.create(reading);
      await load();
      return true;
    } catch (exception) {
      error = _message(exception);
      return false;
    } finally {
      saving = false;
      notifyListeners();
    }
  }

  Future<bool> update(VitalReading reading) async {
    if (reading.id == null) return false;
    final validation = reading.validationError(now: now());
    if (validation != null) {
      error = validation;
      notifyListeners();
      return false;
    }
    saving = true;
    error = null;
    notifyListeners();
    try {
      await repository.update(reading);
      await load();
      return true;
    } catch (exception) {
      error = _message(exception);
      return false;
    } finally {
      saving = false;
      notifyListeners();
    }
  }

  Future<bool> remove(VitalReading reading) async {
    if (reading.id == null) return false;
    saving = true;
    error = null;
    notifyListeners();
    try {
      await repository.delete(reading.id!);
      await load();
      return true;
    } catch (exception) {
      error = _message(exception);
      return false;
    } finally {
      saving = false;
      notifyListeners();
    }
  }

  String _message(Object exception) {
    final text = exception.toString().replaceFirst(
      RegExp(r'^(Auth|State|Postgrest|Argument)Exception: '),
      '',
    );
    return text.isEmpty
        ? 'Không thể tải chỉ số sức khỏe. Vui lòng thử lại.'
        : text;
  }
}
