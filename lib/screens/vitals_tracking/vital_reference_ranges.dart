import 'vital_reading.dart';

enum VitalReferenceFlag {
  withinReference,
  low,
  bloodPressureElevated,
  bloodPressureStage1,
  bloodPressureStage2,
  glucoseElevated,
  glucoseHigh,
  urgentLow,
  urgentHigh,
}

extension VitalReferenceFlagLabel on VitalReferenceFlag {
  bool get isOutside => this != VitalReferenceFlag.withinReference;
  bool get isUrgent =>
      this == VitalReferenceFlag.urgentLow ||
      this == VitalReferenceFlag.urgentHigh;

  String get label => switch (this) {
    VitalReferenceFlag.withinReference => 'Trong khoảng tham chiếu',
    VitalReferenceFlag.low => 'Thấp hơn khoảng tham chiếu',
    VitalReferenceFlag.bloodPressureElevated => 'Huyết áp hơi cao',
    VitalReferenceFlag.bloodPressureStage1 =>
      'Chỉ số thuộc vùng tăng huyết áp độ 1',
    VitalReferenceFlag.bloodPressureStage2 =>
      'Chỉ số thuộc vùng tăng huyết áp độ 2',
    VitalReferenceFlag.glucoseElevated => 'Đường huyết lúc đói ở mức cần lưu ý',
    VitalReferenceFlag.glucoseHigh => 'Đường huyết cao hơn ngưỡng tham chiếu',
    VitalReferenceFlag.urgentLow => 'Thấp nghiêm trọng',
    VitalReferenceFlag.urgentHigh => 'Cao nghiêm trọng',
  };

  String get advice => switch (this) {
    VitalReferenceFlag.withinReference => '',
    VitalReferenceFlag.bloodPressureElevated =>
      'Nên tiếp tục theo dõi và duy trì lối sống lành mạnh.',
    VitalReferenceFlag.bloodPressureStage1 =>
      'Nên đo lại và trao đổi với bác sĩ.',
    VitalReferenceFlag.low ||
    VitalReferenceFlag.bloodPressureStage2 ||
    VitalReferenceFlag.glucoseElevated ||
    VitalReferenceFlag.glucoseHigh =>
      'Nên liên hệ bác sĩ hoặc cơ sở y tế để được tư vấn.',
    VitalReferenceFlag.urgentLow ||
    VitalReferenceFlag.urgentHigh => 'Cần được đánh giá y tế khẩn cấp.',
  };
}

class VitalReferenceRanges {
  const VitalReferenceRanges._();

  static VitalReferenceFlag classify(VitalReading reading) {
    if (reading.metricType == VitalMetricType.bloodPressure) {
      return classifyBloodPressure(reading.systolic!, reading.diastolic!);
    }
    return classifyGlucose(reading.glucoseValue!, reading.glucoseContext!);
  }

  static VitalReferenceFlag classifyBloodPressure(int systolic, int diastolic) {
    if (systolic >= 180 || diastolic >= 120) {
      return VitalReferenceFlag.urgentHigh;
    }
    if (systolic < 90 || diastolic < 60) return VitalReferenceFlag.low;
    if (systolic >= 140 || diastolic >= 90) {
      return VitalReferenceFlag.bloodPressureStage2;
    }
    if (systolic >= 130 || diastolic >= 80) {
      return VitalReferenceFlag.bloodPressureStage1;
    }
    if (systolic >= 120) {
      return VitalReferenceFlag.bloodPressureElevated;
    }
    return VitalReferenceFlag.withinReference;
  }

  static VitalReferenceFlag classifyGlucose(
    double value,
    GlucoseContext context,
  ) {
    if (value < 3.0) return VitalReferenceFlag.urgentLow;
    if (value < 3.9) return VitalReferenceFlag.low;
    if (value >= 33.3) return VitalReferenceFlag.urgentHigh;
    if (context == GlucoseContext.fasting && value >= 5.6) {
      return value >= 7.0
          ? VitalReferenceFlag.glucoseHigh
          : VitalReferenceFlag.glucoseElevated;
    }
    final upper = switch (context) {
      GlucoseContext.fasting => 7.0,
      GlucoseContext.twoHoursAfterMeal => 7.8,
      GlucoseContext.random => 11.1,
    };
    return value >= upper
        ? VitalReferenceFlag.glucoseHigh
        : VitalReferenceFlag.withinReference;
  }

  static String referenceText(
    VitalMetricType metric, [
    GlucoseContext? context,
  ]) {
    if (metric == VitalMetricType.bloodPressure) {
      return 'Khoảng tham chiếu hiển thị: 90–139 / 60–89 mmHg.';
    }
    final upper = switch (context ?? GlucoseContext.fasting) {
      GlucoseContext.fasting => '3,9–6,9',
      GlucoseContext.twoHoursAfterMeal => '3,9–7,7',
      GlucoseContext.random => '3,9–11,0',
    };
    return 'Khoảng tham chiếu hiển thị: $upper mmol/L.';
  }
}
