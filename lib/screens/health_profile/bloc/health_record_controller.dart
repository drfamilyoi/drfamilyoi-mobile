import 'package:flutter/foundation.dart';

import '../health_record.dart';
import '../health_record_repository.dart';

class HealthRecordController extends ChangeNotifier {
  final HealthRecordRepository repository;

  HealthRecordController(this.repository);

  HealthRecord record = const HealthRecord();
  bool loading = true;
  bool saving = false;
  String? error;

  Future<void> load() async {
    if (saving) return;
    loading = true;
    error = null;
    notifyListeners();
    try {
      record = await repository.load() ?? const HealthRecord();
    } catch (exception) {
      error = _message(exception);
    } finally {
      loading = false;
      notifyListeners();
    }
  }

  Future<bool> saveVitals({
    required String? bloodType,
    required double? heightCm,
    required double? weightKg,
  }) {
    return _persist(
      record.copyWith(
        bloodType: bloodType,
        heightCm: heightCm,
        weightKg: weightKg,
      ),
    );
  }

  Future<bool> saveEntry({
    required bool allergy,
    int? index,
    required MedicalEntry entry,
  }) {
    final list = List<MedicalEntry>.from(
      allergy ? record.allergies : record.chronicConditions,
    );
    if (index == null) {
      list.add(entry);
    } else {
      list[index] = entry;
    }
    return _persist(
      allergy
          ? record.copyWith(allergies: list)
          : record.copyWith(chronicConditions: list),
    );
  }

  Future<bool> addEntries({MedicalEntry? allergy, MedicalEntry? chronic}) {
    if (allergy == null && chronic == null) return Future.value(false);
    return _persist(
      record.copyWith(
        allergies: [...record.allergies, ?allergy],
        chronicConditions: [...record.chronicConditions, ?chronic],
      ),
    );
  }

  Future<bool> removeEntry({required bool allergy, required int index}) {
    final list = List<MedicalEntry>.from(
      allergy ? record.allergies : record.chronicConditions,
    )..removeAt(index);
    return _persist(
      allergy
          ? record.copyWith(allergies: list)
          : record.copyWith(chronicConditions: list),
    );
  }

  Future<bool> _persist(HealthRecord next) async {
    if (saving || loading) return false;
    saving = true;
    error = null;
    notifyListeners();
    try {
      record = await repository.save(next);
      return true;
    } catch (exception) {
      error = _message(exception);
      return false;
    } finally {
      saving = false;
      notifyListeners();
    }
  }

  String _message(Object exception) {
    final text = exception.toString().replaceFirst(
      RegExp(r'^(Auth|State|Postgrest)Exception: '),
      '',
    );
    return text.isEmpty ? 'Không thể tải hồ sơ sức khỏe.' : text;
  }
}
