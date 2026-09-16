import 'package:drfamilyoi_mobile_pharmacist/screens/health_profile/bloc/health_record_controller.dart';
import 'package:drfamilyoi_mobile_pharmacist/screens/health_profile/health_record.dart';
import 'package:drfamilyoi_mobile_pharmacist/screens/health_profile/health_record_repository.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'controller creates, edits, and removes every health-record field',
    () async {
      final repository = MemoryHealthRecordRepository();
      final controller = HealthRecordController(repository);

      await controller.load();
      expect(controller.record.id, isNull);

      expect(
        await controller.saveVitals(
          bloodType: 'AB+',
          heightCm: 170,
          weightKg: 68,
        ),
        isTrue,
      );
      expect(controller.record.bloodType, 'AB+');
      expect(controller.record.bmi, closeTo(23.53, 0.01));

      expect(
        await controller.saveEntry(
          allergy: true,
          entry: const MedicalEntry(name: 'Penicillin', severity: 'Cao'),
        ),
        isTrue,
      );
      expect(
        await controller.saveEntry(
          allergy: false,
          entry: const MedicalEntry(name: 'Tăng huyết áp'),
        ),
        isTrue,
      );

      await controller.saveEntry(
        allergy: true,
        index: 0,
        entry: const MedicalEntry(name: 'Aspirin', severity: 'Trung bình'),
      );
      expect(controller.record.allergies.single.name, 'Aspirin');

      await controller.removeEntry(allergy: true, index: 0);
      expect(controller.record.allergies, isEmpty);
      expect(controller.record.chronicConditions.single.name, 'Tăng huyết áp');

      await controller.saveVitals(
        bloodType: null,
        heightCm: null,
        weightKg: null,
      );
      expect(controller.record.bloodType, isNull);
      expect(controller.record.heightCm, isNull);
      expect(controller.record.weightKg, isNull);
      expect(repository.saveCount, 6);
    },
  );

  test(
    'controller exposes repository failures and keeps the last record',
    () async {
      final repository = MemoryHealthRecordRepository(
        initial: const HealthRecord(id: 'health-1', bloodType: 'O+'),
      );
      final controller = HealthRecordController(repository);
      await controller.load();
      repository.failure = StateError('Mất kết nối');

      expect(
        await controller.saveVitals(
          bloodType: 'A+',
          heightCm: null,
          weightKg: null,
        ),
        isFalse,
      );
      expect(controller.record.bloodType, 'O+');
      expect(controller.error, contains('Mất kết nối'));
    },
  );
}

class MemoryHealthRecordRepository implements HealthRecordRepository {
  HealthRecord? current;
  Object? failure;
  int saveCount = 0;

  MemoryHealthRecordRepository({HealthRecord? initial}) : current = initial;

  @override
  Future<HealthRecord?> load() async {
    if (failure != null) throw failure!;
    return current;
  }

  @override
  Future<HealthRecord> save(HealthRecord record) async {
    if (failure != null) throw failure!;
    saveCount++;
    current = record.copyWith(id: record.id ?? 'health-1');
    return current!;
  }
}
