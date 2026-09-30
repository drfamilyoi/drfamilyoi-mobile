import 'package:drfamilyoi_mobile_pharmacist/screens/vitals_tracking/vital_reading.dart';
import 'package:drfamilyoi_mobile_pharmacist/screens/vitals_tracking/vital_reference_ranges.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final now = DateTime(2026, 9, 30, 10);

  test('blood pressure maps to Supabase JSON and validates its shape', () {
    final reading = VitalReading.bloodPressure(
      systolic: 128,
      diastolic: 82,
      heartRate: 72,
      isMedicationTaken: true,
      measuredAt: now,
      note: '  Buổi sáng  ',
    );
    final json = reading.toInsertJson('user-1');

    expect(json['user_id'], 'user-1');
    expect(json['metric_type'], 'blood_pressure');
    expect(json['systolic'], 128);
    expect(json['diastolic'], 82);
    expect(json['heart_rate'], 72);
    expect(json['is_medication_taken'], isTrue);
    expect(json['glucose_value'], isNull);
    expect(json['insulin_units'], isNull);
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
      'insulin_units': '4.5',
      'measured_at': '2026-09-30T03:00:00Z',
      'note': null,
    });

    expect(reading.glucoseValue, 8.2);
    expect(reading.glucoseContext, GlucoseContext.twoHoursAfterMeal);
    expect(reading.insulinUnits, 4.5);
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

  test('blood glucose maps and validates an optional insulin dose', () {
    final reading = VitalReading.bloodGlucose(
      value: 6.4,
      context: GlucoseContext.fasting,
      insulinUnits: 7.5,
      measuredAt: now,
    );

    expect(reading.toInsertJson('user-1')['insulin_units'], 7.5);
    expect(reading.validationError(now: now), isNull);
    expect(
      VitalReading.bloodGlucose(
        value: 6.4,
        context: GlucoseContext.fasting,
        insulinUnits: 1000.01,
        measuredAt: now,
      ).validationError(now: now),
      'Liều insulin phải trong khoảng 0,01–1.000 đơn vị.',
    );
  });

  test('rejects impossible values but not out-of-reference values', () {
    expect(
      VitalReading.bloodPressure(
        systolic: 400,
        diastolic: 5,
        heartRate: 72,
        measuredAt: now,
      ).validationError(now: now),
      'Tâm thu phải trong khoảng 20–300 mmHg và tâm trương trong khoảng 15–250 mmHg.',
    );
    expect(
      VitalReading.bloodGlucose(
        value: 0.9,
        context: GlucoseContext.random,
        measuredAt: now,
      ).validationError(now: now),
      'Đường huyết phải trong khoảng 1,0–60,0 mmol/L.',
    );
    expect(
      VitalReading.bloodPressure(
        systolic: 30,
        diastolic: 15,
        heartRate: 15,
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
        heartRate: 72,
        measuredAt: now,
      ).validationError(now: now),
      isNotNull,
    );
    expect(
      VitalReading.bloodPressure(
        systolic: 160,
        diastolic: 95,
        heartRate: 72,
        measuredAt: now,
      ).validationError(now: now),
      isNull,
    );
  });

  test('validates heart rate and rejects any future measurement time', () {
    expect(
      VitalReading.bloodPressure(
        systolic: 120,
        diastolic: 80,
        heartRate: 14,
        measuredAt: now.subtract(const Duration(hours: 2)),
      ).validationError(now: now),
      'Nhịp tim phải trong khoảng 15–300 nhịp/phút.',
    );
    expect(
      VitalReading.bloodPressure(
        systolic: 120,
        diastolic: 80,
        heartRate: 72,
        measuredAt: now.subtract(const Duration(days: 30, hours: 4)),
      ).validationError(now: now),
      isNull,
    );
    expect(
      VitalReading.bloodPressure(
        systolic: 120,
        diastolic: 80,
        heartRate: 72,
        measuredAt: now.add(const Duration(seconds: 1)),
      ).validationError(now: now),
      'Thời điểm đo không thể ở trong tương lai.',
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
