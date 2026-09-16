import 'package:drfamilyoi_mobile_pharmacist/screens/health_profile/health_record.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('HealthRecord JSONB contract', () {
    test('reads current objects and legacy strings/chronic key', () {
      final record = HealthRecord.fromDatabaseJson({
        'id': 'profile-1',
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
      expect(record.allergies.first.severity, 'Cao');
      expect(record.chronicConditions.single.name, 'Tăng huyết áp');
      expect(record.bmi, closeTo(25, 0.001));
    });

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
}
