import 'vital_reading.dart';

enum VitalReferenceFlag { withinReference, low, high }

extension VitalReferenceFlagLabel on VitalReferenceFlag {
  bool get isOutside => this != VitalReferenceFlag.withinReference;

  String get label => switch (this) {
    VitalReferenceFlag.withinReference => 'Trong khoảng tham chiếu',
    VitalReferenceFlag.low => 'Thấp hơn khoảng tham chiếu',
    VitalReferenceFlag.high => 'Cao hơn khoảng tham chiếu',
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
    if (systolic < 90 || diastolic < 60) return VitalReferenceFlag.low;
    if (systolic >= 140 || diastolic >= 90) return VitalReferenceFlag.high;
    return VitalReferenceFlag.withinReference;
  }

  static VitalReferenceFlag classifyGlucose(
    double value,
    GlucoseContext context,
  ) {
    if (value < 3.9) return VitalReferenceFlag.low;
    final upper = switch (context) {
      GlucoseContext.fasting => 7.0,
      GlucoseContext.twoHoursAfterMeal => 7.8,
      GlucoseContext.random => 11.1,
    };
    return value >= upper
        ? VitalReferenceFlag.high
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
