import 'package:drfamilyoi_mobile_pharmacist/screens/vitals_tracking/vital_reading.dart';
import 'package:drfamilyoi_mobile_pharmacist/screens/vitals_tracking/vital_reference_ranges.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final now = DateTime(2026, 9, 30, 10);

  test('blood pressure maps to Supabase JSON and validates its shape', () {
    final reading = VitalReading.bloodPressure(
      systolic: 128,
      diastolic: 82,
      measuredAt: now,
      note: '  Buổi sáng  ',
    );
    final json = reading.toInsertJson('user-1');

    expect(json['user_id'], 'user-1');
    expect(json['metric_type'], 'blood_pressure');
    expect(json['systolic'], 128);
    expect(json['diastolic'], 82);
    expect(json['glucose_value'], isNull);
    expect(json['note'], 'Buổi sáng');
    expect(reading.validationError(now: now), isNull);
  });

  test('blood glucose parses numeric JSON and requires context', () {
    final reading = VitalReading.fromJson({
      'id': 'g1',
      'metric_type': 'blood_glucose',
      'systolic': null,
      'diastolic': null,
      'glucose_value': '8.2',
      'glucose_context': 'two_hours_after_meal',
      'measured_at': '2026-09-30T03:00:00Z',
      'note': null,
    });

    expect(reading.glucoseValue, 8.2);
    expect(reading.glucoseContext, GlucoseContext.twoHoursAfterMeal);
    expect(reading.validationError(now: now), isNull);
    expect(
      VitalReading(
        metricType: VitalMetricType.bloodGlucose,
        glucoseValue: 5.4,
        measuredAt: now,
      ).validationError(now: now),
      contains('bối cảnh'),
    );
  });

  test('rejects impossible values but not out-of-reference values', () {
    expect(
      VitalReading.bloodPressure(
        systolic: 70,
        diastolic: 80,
        measuredAt: now,
      ).validationError(now: now),
      isNotNull,
    );
    expect(
      VitalReading.bloodPressure(
        systolic: 160,
        diastolic: 95,
        measuredAt: now,
      ).validationError(now: now),
      isNull,
    );
  });

  test('reference thresholds cover BP and every glucose context', () {
    expect(
      VitalReferenceRanges.classifyBloodPressure(89, 70),
      VitalReferenceFlag.low,
    );
    expect(
      VitalReferenceRanges.classifyBloodPressure(139, 89),
      VitalReferenceFlag.withinReference,
    );
    expect(
      VitalReferenceRanges.classifyBloodPressure(140, 89),
      VitalReferenceFlag.high,
    );
    expect(
      VitalReferenceRanges.classifyGlucose(3.8, GlucoseContext.fasting),
      VitalReferenceFlag.low,
    );
    expect(
      VitalReferenceRanges.classifyGlucose(6.9, GlucoseContext.fasting),
      VitalReferenceFlag.withinReference,
    );
    expect(
      VitalReferenceRanges.classifyGlucose(7.0, GlucoseContext.fasting),
      VitalReferenceFlag.high,
    );
    expect(
      VitalReferenceRanges.classifyGlucose(
        7.8,
        GlucoseContext.twoHoursAfterMeal,
      ),
      VitalReferenceFlag.high,
    );
    expect(
      VitalReferenceRanges.classifyGlucose(11.0, GlucoseContext.random),
      VitalReferenceFlag.withinReference,
    );
    expect(
      VitalReferenceRanges.classifyGlucose(11.1, GlucoseContext.random),
      VitalReferenceFlag.high,
    );
  });
}
