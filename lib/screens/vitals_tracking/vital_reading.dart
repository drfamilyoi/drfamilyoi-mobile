enum VitalMetricType { bloodPressure, bloodGlucose }

enum GlucoseContext { fasting, twoHoursAfterMeal, random }

extension VitalMetricTypeValue on VitalMetricType {
  String get databaseValue => switch (this) {
    VitalMetricType.bloodPressure => 'blood_pressure',
    VitalMetricType.bloodGlucose => 'blood_glucose',
  };

  String get label => switch (this) {
    VitalMetricType.bloodPressure => 'Huyết áp',
    VitalMetricType.bloodGlucose => 'Đường huyết',
  };

  static VitalMetricType fromDatabase(String value) => switch (value) {
    'blood_pressure' => VitalMetricType.bloodPressure,
    'blood_glucose' => VitalMetricType.bloodGlucose,
    _ => throw FormatException('Unknown vital metric type: $value'),
  };
}

extension GlucoseContextValue on GlucoseContext {
  String get databaseValue => switch (this) {
    GlucoseContext.fasting => 'fasting',
    GlucoseContext.twoHoursAfterMeal => 'two_hours_after_meal',
    GlucoseContext.random => 'random',
  };

  String get label => switch (this) {
    GlucoseContext.fasting => 'Lúc đói',
    GlucoseContext.twoHoursAfterMeal => 'Sau ăn 2 giờ',
    GlucoseContext.random => 'Ngẫu nhiên',
  };

  static GlucoseContext fromDatabase(String value) => switch (value) {
    'fasting' => GlucoseContext.fasting,
    'two_hours_after_meal' => GlucoseContext.twoHoursAfterMeal,
    'random' => GlucoseContext.random,
    _ => throw FormatException('Unknown glucose context: $value'),
  };
}

class VitalReading {
  final String? id;
  final VitalMetricType metricType;
  final int? systolic;
  final int? diastolic;
  final double? glucoseValue;
  final GlucoseContext? glucoseContext;
  final DateTime measuredAt;
  final String? note;

  const VitalReading({
    this.id,
    required this.metricType,
    this.systolic,
    this.diastolic,
    this.glucoseValue,
    this.glucoseContext,
    required this.measuredAt,
    this.note,
  });

  factory VitalReading.bloodPressure({
    String? id,
    required int systolic,
    required int diastolic,
    required DateTime measuredAt,
    String? note,
  }) => VitalReading(
    id: id,
    metricType: VitalMetricType.bloodPressure,
    systolic: systolic,
    diastolic: diastolic,
    measuredAt: measuredAt,
    note: note,
  );

  factory VitalReading.bloodGlucose({
    String? id,
    required double value,
    required GlucoseContext context,
    required DateTime measuredAt,
    String? note,
  }) => VitalReading(
    id: id,
    metricType: VitalMetricType.bloodGlucose,
    glucoseValue: value,
    glucoseContext: context,
    measuredAt: measuredAt,
    note: note,
  );

  factory VitalReading.fromJson(Map<String, dynamic> json) {
    final metric = VitalMetricTypeValue.fromDatabase(
      json['metric_type'] as String,
    );
    final glucose = json['glucose_value'];
    return VitalReading(
      id: json['id'] as String?,
      metricType: metric,
      systolic: (json['systolic'] as num?)?.toInt(),
      diastolic: (json['diastolic'] as num?)?.toInt(),
      glucoseValue: glucose == null ? null : double.parse(glucose.toString()),
      glucoseContext: json['glucose_context'] == null
          ? null
          : GlucoseContextValue.fromDatabase(json['glucose_context'] as String),
      measuredAt: DateTime.parse(json['measured_at'] as String).toLocal(),
      note: json['note'] as String?,
    );
  }

  Map<String, dynamic> toInsertJson(String userId) => {
    'user_id': userId,
    'metric_type': metricType.databaseValue,
    'systolic': systolic,
    'diastolic': diastolic,
    'glucose_value': glucoseValue,
    'glucose_context': glucoseContext?.databaseValue,
    'measured_at': measuredAt.toUtc().toIso8601String(),
    'note': _cleanNote(note),
  };

  String? validationError({DateTime? now}) {
    final current = now ?? DateTime.now();
    if (measuredAt.isAfter(current.add(const Duration(minutes: 1)))) {
      return 'Thời điểm đo không thể ở trong tương lai.';
    }
    if (note != null && note!.trim().length > 500) {
      return 'Ghi chú không được dài quá 500 ký tự.';
    }
    if (metricType == VitalMetricType.bloodPressure) {
      if (systolic == null || diastolic == null) {
        return 'Vui lòng nhập đủ huyết áp tâm thu và tâm trương.';
      }
      if (systolic! < 20 ||
          systolic! > 300 ||
          diastolic! < 10 ||
          diastolic! > 250) {
        return 'Tâm thu phải trong khoảng 20–300 mmHg và tâm trương trong khoảng 10–250 mmHg.';
      }
      if (systolic! <= diastolic!) {
        return 'Huyết áp tâm thu phải lớn hơn tâm trương.';
      }
    } else {
      if (glucoseValue == null || glucoseContext == null) {
        return 'Vui lòng nhập đường huyết và bối cảnh đo.';
      }
      if (glucoseValue! < 0.1 || glucoseValue! > 60) {
        return 'Đường huyết phải trong khoảng 0,1–60,0 mmol/L.';
      }
    }
    return null;
  }

  static String? _cleanNote(String? value) {
    final clean = value?.trim();
    return clean == null || clean.isEmpty ? null : clean;
  }
}
