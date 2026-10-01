import 'package:flutter/foundation.dart';

import 'vital_reading.dart';
import 'vital_reading_repository.dart';

enum VitalPeriod { day, week, month, quarter }

/// Cách chia trục hoành theo thời gian của biểu đồ.
enum VitalChartScale {
  /// Tab Tuần: 7 ngày, mỗi ngày một điểm, nhãn T2…CN.
  week,

  /// Tab Quý: 3 tháng, mỗi ngày một chấm, nhãn từng tháng.
  quarter,

  /// Tab Tháng: 12 tháng, mỗi tháng một chấm, nhãn tháng lẻ.
  year,
}

extension VitalChartScaleDetails on VitalChartScale {
  /// Số ô trên trục: ngày với [VitalChartScale.week], tháng với hai loại kia.
  int get slots => switch (this) {
    VitalChartScale.week => 7,
    VitalChartScale.quarter => 3,
    VitalChartScale.year => 12,
  };

  bool get slotIsDay => this == VitalChartScale.week;
  bool get groupsByMonth => this == VitalChartScale.year;
}

/// Trục hoành theo thời gian, ô đầu tiên bắt đầu từ [start].
typedef VitalTimeAxis = ({DateTime start, VitalChartScale scale});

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

  /// Tháng xem 12 tháng gần nhất như Samsung Health (trục ghi Tháng 1, 3,
  /// 5… 11); Quý xem tháng này và hai tháng trước, trục chia theo từng tháng.
  DateTime start(DateTime now) {
    if (this == VitalPeriod.month) return DateTime(now.year, now.month - 11);
    if (this == VitalPeriod.quarter) return DateTime(now.year, now.month - 2);
    return rollingStart(now);
  }

  /// [days] ngày tính lùi từ hôm nay, bất kể tab biểu đồ chia trục thế nào.
  DateTime rollingStart(DateTime now) {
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
  VitalPeriod period = VitalPeriod.day;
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
      readings = await repository.load(
        metricType: metric,
        from: rangeFrom,
        to: rangeTo,
      );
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

  DateTime get rangeFrom => hasCustomRange ? customFrom! : period.start(now());
  DateTime get rangeTo => hasCustomRange ? customTo! : now();

  /// Trục hoành theo thời gian cho tab Tuần, Quý, Tháng; null là trục theo
  /// thứ tự bản ghi (tab Ngày, khoảng tùy chỉnh).
  VitalTimeAxis? get timeAxis {
    if (hasCustomRange) return null;
    final scale = switch (period) {
      VitalPeriod.week => VitalChartScale.week,
      VitalPeriod.quarter => VitalChartScale.quarter,
      VitalPeriod.month => VitalChartScale.year,
      VitalPeriod.day => null,
    };
    return scale == null ? null : (start: period.start(now()), scale: scale);
  }

  /// Bỏ khoảng tùy chỉnh, quay về tab đang chọn.
  Future<void> clearCustomRange() async {
    if (!hasCustomRange) return;
    customFrom = null;
    customTo = null;
    await load();
  }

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
