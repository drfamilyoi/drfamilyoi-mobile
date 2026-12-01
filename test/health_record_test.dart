import 'package:drfamilyoi_mobile_pharmacist/screens/health_profile/health_record.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('HealthRecord JSONB contract', () {
    test('reads current objects and legacy strings/chronic key', () {
      final record = HealthRecord.fromDatabaseJson({
        'id': 'profile-1',
        'patient_name': 'Nguyễn Thị Lan',
        'date_of_birth': '1957-05-12',
        'gender': 'FEMALE',
        'blood_type': 'O+',
        'height_cm': 180,
        'weight_kg': '81',
        'medical_data': {
          'allergies': [
            {'name': 'Penicillin', 'severity': 'Cao'},
            'Tôm cua',
          ],
          'chronic': [
            {'name': 'Tăng huyết áp'},
          ],
        },
      });

      expect(record.allergies.map((e) => e.name), ['Penicillin', 'Tôm cua']);
      expect(record.patientName, 'Nguyễn Thị Lan');
      expect(record.dateOfBirth, DateTime(1957, 5, 12));
      expect(record.gender, 'FEMALE');
      expect(record.allergies.first.severity, 'Cao');
      expect(record.chronicConditions.single.name, 'Tăng huyết áp');
      expect(record.bmi, closeTo(25, 0.001));
    });

    test(
      'keeps entries written by both health editors without duplicating shared names',
      () {
        final record = HealthRecord.fromDatabaseJson({
          'medical_data': {
            'chronic_conditions': ['Hen suyễn'],
            'chronic': ['hen suyễn', 'Tăng huyết áp'],
          },
        });
        expect(record.chronicConditions.map((entry) => entry.name), [
          'Hen suyễn',
          'Tăng huyết áp',
        ]);
        final medical = record.toUpsertJson('user-1')['medical_data'] as Map;
        expect(medical['chronic_conditions'], [
          {'name': 'Hen suyễn'},
          {'name': 'Tăng huyết áp'},
        ]);
        expect(medical.containsKey('chronic'), isFalse);
      },
    );

    test('writes canonical JSON and preserves unrelated AI data', () {
      const record = HealthRecord(
        bloodType: ' A+ ',
        heightCm: 160,
        weightKg: 50,
        allergies: [MedicalEntry(name: 'Penicillin', severity: 'Cao')],
        chronicConditions: [MedicalEntry(name: 'Hen suyễn')],
        sourceMedicalData: {
          'current_drugs': ['Metformin'],
          'chronic': ['legacy'],
        },
      );

      final json = record.toUpsertJson('user-1');
      final medical = json['medical_data'] as Map<String, dynamic>;

      expect(json['user_id'], 'user-1');
      expect(json['blood_type'], 'A+');
      expect(medical['current_drugs'], ['Metformin']);
      expect(medical.containsKey('chronic'), isFalse);
      expect(medical['allergies'], [
        {'name': 'Penicillin', 'severity': 'Cao'},
      ]);
      expect(medical['chronic_conditions'], [
        {'name': 'Hen suyễn'},
      ]);
    });

    test(
      'empty scalar values serialize as null and empty lists stay valid',
      () {
        const record = HealthRecord(bloodType: '   ');
        final json = record.toUpsertJson('user-1');
        final medical = json['medical_data'] as Map<String, dynamic>;

        expect(json['blood_type'], isNull);
        expect(medical['allergies'], isEmpty);
        expect(medical['chronic_conditions'], isEmpty);
      },
    );
  });

  group('adult BMI classification', () {
    HealthRecord recordFor(double bmi) =>
        HealthRecord(heightCm: 100, weightKg: bmi);

    test('covers every WHO adult category and boundary', () {
      expect(recordFor(18.49).bmiStatus, BmiStatus.underweight);
      expect(recordFor(18.5).bmiStatus, BmiStatus.normal);
      expect(recordFor(24.99).bmiStatus, BmiStatus.normal);
      expect(recordFor(25).bmiStatus, BmiStatus.overweight);
      expect(recordFor(29.99).bmiStatus, BmiStatus.overweight);
      expect(recordFor(30).bmiStatus, BmiStatus.obesityClassI);
      expect(recordFor(34.99).bmiStatus, BmiStatus.obesityClassI);
      expect(recordFor(35).bmiStatus, BmiStatus.obesityClassII);
      expect(recordFor(39.99).bmiStatus, BmiStatus.obesityClassII);
      expect(recordFor(40).bmiStatus, BmiStatus.obesityClassIII);
    });

    test('exposes concise Vietnamese labels', () {
      expect(BmiStatus.underweight.label, 'Thiếu cân');
      expect(BmiStatus.normal.label, 'Bình thường');
      expect(BmiStatus.overweight.label, 'Thừa cân');
      expect(BmiStatus.obesityClassI.label, 'Béo phì độ I');
      expect(BmiStatus.obesityClassII.label, 'Béo phì độ II');
      expect(BmiStatus.obesityClassIII.label, 'Béo phì độ III');
    });

    test('does not classify invalid measurements', () {
      expect(const HealthRecord(heightCm: 0, weightKg: 50).bmiStatus, isNull);
      expect(
        const HealthRecord(heightCm: -170, weightKg: 50).bmiStatus,
        isNull,
      );
      expect(const HealthRecord(heightCm: 170, weightKg: 0).bmiStatus, isNull);
    });
  });
}
