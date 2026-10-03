import 'package:flutter/foundation.dart';

import 'dashboard_repository.dart';
import 'medication_timeline.dart';

class DashboardController extends ChangeNotifier {
  final DashboardRepository repository;
  final DateTime Function() now;

  DashboardController(this.repository, {DateTime Function()? now})
    : now = now ?? DateTime.now;

  List<DashboardPatient> patients = const [];
  List<MedicationTimelineDose> doses = const [];
  DashboardPatient? selectedPatient;
  bool loading = true;
  String? loadError;
  String? actionError;
  final Set<String> _savingSchedules = {};

  bool isSaving(String scheduleId) => _savingSchedules.contains(scheduleId);

  Future<void> load() async {
    loading = true;
    loadError = null;
    notifyListeners();
    try {
      patients = await repository.loadAccessiblePatients();
      if (patients.isEmpty) {
        throw StateError('Không tìm thấy hồ sơ người dùng hiện tại.');
      }
      final previousId = selectedPatient?.id;
      selectedPatient =
          patients.where((patient) => patient.id == previousId).firstOrNull ??
          patients.where((patient) => patient.isSelf).firstOrNull ??
          patients.first;
      doses = await repository.loadTimeline(
        patientId: selectedPatient!.id,
        date: now(),
      );
    } catch (error) {
      loadError = _message(error);
      doses = const [];
    } finally {
      loading = false;
      notifyListeners();
    }
  }

  Future<void> selectPatient(String patientId) async {
    final patient = patients.where((item) => item.id == patientId).firstOrNull;
    if (patient == null || patient.id == selectedPatient?.id) {
      return;
    }
    selectedPatient = patient;
    await _loadSelected();
  }

  Future<void> refresh() => _loadSelected();

  Future<void> _loadSelected() async {
    loading = true;
    loadError = null;
    notifyListeners();
    try {
      doses = await repository.loadTimeline(
        patientId: selectedPatient!.id,
        date: now(),
      );
    } catch (error) {
      loadError = _message(error);
      doses = const [];
    } finally {
      loading = false;
      notifyListeners();
    }
  }

  Future<bool> markTaken(MedicationTimelineDose dose) async {
    if (_savingSchedules.contains(dose.scheduleId) || !dose.canEdit) {
      return false;
    }
    final index = doses.indexWhere(
      (item) => item.scheduleId == dose.scheduleId,
    );
    if (index < 0 || dose.stateAt(now()) == MedicationDoseState.taken) {
      return false;
    }

    _savingSchedules.add(dose.scheduleId);
    actionError = null;
    final original = doses[index];
    final optimistic = original.copyWith(logStatus: 'TAKEN', takenAt: now());
    doses = [...doses]..[index] = optimistic;
    notifyListeners();
    try {
      final saved = await repository.markTaken(
        scheduleId: dose.scheduleId,
        scheduledDate: dose.scheduledAt,
      );
      final currentIndex = doses.indexWhere(
        (item) => item.scheduleId == dose.scheduleId,
      );
      if (currentIndex >= 0) {
        doses = [...doses]
          ..[currentIndex] = original.copyWith(
            logId: saved.logId,
            logStatus: saved.status,
            takenAt: saved.takenAt,
          );
      }
      return true;
    } catch (error) {
      final currentIndex = doses.indexWhere(
        (item) => item.scheduleId == dose.scheduleId,
      );
      if (currentIndex >= 0) doses = [...doses]..[currentIndex] = original;
      actionError = _message(error);
      return false;
    } finally {
      _savingSchedules.remove(dose.scheduleId);
      notifyListeners();
    }
  }

  String _message(Object error) {
    final text = error.toString().replaceFirst(
      RegExp(r'^(Auth|State|Postgrest|Argument)Exception: '),
      '',
    );
    return text.isEmpty ? 'Không thể tải lịch thuốc. Vui lòng thử lại.' : text;
  }
}

extension _FirstOrNull<T> on Iterable<T> {
  T? get firstOrNull => isEmpty ? null : first;
}
