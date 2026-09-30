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
        systolic: 400,
        diastolic: 5,
        measuredAt: now,
      ).validationError(now: now),
      'Tâm thu phải trong khoảng 20–300 mmHg và tâm trương trong khoảng 10–250 mmHg.',
    );
    expect(
      VitalReading.bloodGlucose(
        value: 60.1,
        context: GlucoseContext.random,
        measuredAt: now,
      ).validationError(now: now),
      'Đường huyết phải trong khoảng 0,1–60,0 mmol/L.',
    );
    expect(
      VitalReading.bloodPressure(
        systolic: 30,
        diastolic: 10,
        measuredAt: now,
      ).validationError(now: now),
      isNull,
    );
    expect(
      VitalReading.bloodGlucose(
        value: 50,
        context: GlucoseContext.random,
        measuredAt: now,
      ).validationError(now: now),
      isNull,
    );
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

  test('blood pressure thresholds cover every warning category', () {
    expect(
      VitalReferenceRanges.classifyBloodPressure(89, 70),
      VitalReferenceFlag.low,
    );
    expect(
      VitalReferenceRanges.classifyBloodPressure(119, 79),
      VitalReferenceFlag.withinReference,
    );
    expect(
      VitalReferenceRanges.classifyBloodPressure(120, 79),
      VitalReferenceFlag.bloodPressureElevated,
    );
    expect(
      VitalReferenceRanges.classifyBloodPressure(129, 80),
      VitalReferenceFlag.bloodPressureStage1,
    );
    expect(
      VitalReferenceRanges.classifyBloodPressure(139, 89),
      VitalReferenceFlag.bloodPressureStage1,
    );
    expect(
      VitalReferenceRanges.classifyBloodPressure(140, 89),
      VitalReferenceFlag.bloodPressureStage2,
    );
    expect(
      VitalReferenceRanges.classifyBloodPressure(180, 100),
      VitalReferenceFlag.urgentHigh,
    );
  });

  test('glucose thresholds cover fasting and other measurement contexts', () {
    expect(
      VitalReferenceRanges.classifyGlucose(3.8, GlucoseContext.fasting),
      VitalReferenceFlag.low,
    );
    expect(
      VitalReferenceRanges.classifyGlucose(2.9, GlucoseContext.fasting),
      VitalReferenceFlag.urgentLow,
    );
    expect(
      VitalReferenceRanges.classifyGlucose(5.5, GlucoseContext.fasting),
      VitalReferenceFlag.withinReference,
    );
    expect(
      VitalReferenceRanges.classifyGlucose(5.6, GlucoseContext.fasting),
      VitalReferenceFlag.glucoseElevated,
    );
    expect(
      VitalReferenceRanges.classifyGlucose(6.9, GlucoseContext.fasting),
      VitalReferenceFlag.glucoseElevated,
    );
    expect(
      VitalReferenceRanges.classifyGlucose(7.0, GlucoseContext.fasting),
      VitalReferenceFlag.glucoseHigh,
    );
    expect(
      VitalReferenceRanges.classifyGlucose(
        7.8,
        GlucoseContext.twoHoursAfterMeal,
      ),
      VitalReferenceFlag.glucoseHigh,
    );
    expect(
      VitalReferenceRanges.classifyGlucose(11.0, GlucoseContext.random),
      VitalReferenceFlag.withinReference,
    );
    expect(
      VitalReferenceRanges.classifyGlucose(11.1, GlucoseContext.random),
      VitalReferenceFlag.glucoseHigh,
    );
    expect(
      VitalReferenceRanges.classifyGlucose(33.3, GlucoseContext.random),
      VitalReferenceFlag.urgentHigh,
    );
  });
}
