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
  final int? heartRate;
  final bool? isMedicationTaken;
  final double? glucoseValue;
  final GlucoseContext? glucoseContext;
  final double? insulinUnits;
  final DateTime measuredAt;
  final String? note;

  const VitalReading({
    this.id,
    required this.metricType,
    this.systolic,
    this.diastolic,
    this.heartRate,
    this.isMedicationTaken,
    this.glucoseValue,
    this.glucoseContext,
    this.insulinUnits,
    required this.measuredAt,
    this.note,
  });

  factory VitalReading.bloodPressure({
    String? id,
    required int systolic,
    required int diastolic,
    required int heartRate,
    bool? isMedicationTaken,
    required DateTime measuredAt,
    String? note,
  }) => VitalReading(
    id: id,
    metricType: VitalMetricType.bloodPressure,
    systolic: systolic,
    diastolic: diastolic,
    heartRate: heartRate,
    isMedicationTaken: isMedicationTaken,
    measuredAt: measuredAt,
    note: note,
  );

  factory VitalReading.bloodGlucose({
    String? id,
    required double value,
    required GlucoseContext context,
    double? insulinUnits,
    required DateTime measuredAt,
    String? note,
  }) => VitalReading(
    id: id,
    metricType: VitalMetricType.bloodGlucose,
    glucoseValue: value,
    glucoseContext: context,
    insulinUnits: insulinUnits,
    measuredAt: measuredAt,
    note: note,
  );

  factory VitalReading.fromJson(Map<String, dynamic> json) {
    final metric = VitalMetricTypeValue.fromDatabase(
      json['metric_type'] as String,
    );
    final glucose = json['glucose_value'];
    final insulin = json['insulin_units'];
    return VitalReading(
      id: json['id'] as String?,
      metricType: metric,
      systolic: (json['systolic'] as num?)?.toInt(),
      diastolic: (json['diastolic'] as num?)?.toInt(),
      heartRate: (json['heart_rate'] as num?)?.toInt(),
      isMedicationTaken: json['is_medication_taken'] as bool?,
      glucoseValue: glucose == null ? null : double.parse(glucose.toString()),
      glucoseContext: json['glucose_context'] == null
          ? null
          : GlucoseContextValue.fromDatabase(json['glucose_context'] as String),
      insulinUnits: insulin == null ? null : double.parse(insulin.toString()),
      measuredAt: DateTime.parse(json['measured_at'] as String).toLocal(),
      note: json['note'] as String?,
    );
  }

  Map<String, dynamic> toInsertJson(String userId) => {
    'user_id': userId,
    'metric_type': metricType.databaseValue,
    'systolic': systolic,
    'diastolic': diastolic,
    'heart_rate': heartRate,
    'is_medication_taken': isMedicationTaken,
    'glucose_value': glucoseValue,
    'glucose_context': glucoseContext?.databaseValue,
    'insulin_units': insulinUnits,
    'measured_at': measuredAt.toUtc().toIso8601String(),
    'note': _cleanNote(note),
  };

  String? validationError({DateTime? now}) {
    final current = now ?? DateTime.now();
    if (measuredAt.isAfter(current)) {
      return 'Thời điểm đo không thể ở trong tương lai.';
    }
    if (note != null && note!.trim().length > 500) {
      return 'Ghi chú không được dài quá 500 ký tự.';
    }
    if (metricType == VitalMetricType.bloodPressure) {
      if (systolic == null || diastolic == null || heartRate == null) {
        return 'Vui lòng nhập đủ tâm thu, tâm trương và nhịp tim.';
      }
      if (systolic! < 20 ||
          systolic! > 300 ||
          diastolic! < 15 ||
          diastolic! > 250) {
        return 'Tâm thu phải trong khoảng 20–300 mmHg và tâm trương trong khoảng 15–250 mmHg.';
      }
      if (systolic! <= diastolic!) {
        return 'Huyết áp tâm thu phải lớn hơn tâm trương.';
      }
      if (heartRate! < 15 || heartRate! > 300) {
        return 'Nhịp tim phải trong khoảng 15–300 nhịp/phút.';
      }
    } else {
      if (glucoseValue == null || glucoseContext == null) {
        return 'Vui lòng nhập đường huyết và bối cảnh đo.';
      }
      if (glucoseValue! < 1 || glucoseValue! > 60) {
        return 'Đường huyết phải trong khoảng 1,0–60,0 mmol/L.';
      }
      if (insulinUnits != null &&
          (insulinUnits! < 0.01 || insulinUnits! > 1000)) {
        return 'Liều insulin phải trong khoảng 0,01–1.000 đơn vị.';
      }
    }
    return null;
  }

  static String? _cleanNote(String? value) {
    final clean = value?.trim();
    return clean == null || clean.isEmpty ? null : clean;
  }
}
