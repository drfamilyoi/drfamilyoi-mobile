import 'medication_timeline.dart';

abstract interface class DashboardRepository {
  Future<List<DashboardPatient>> loadAccessiblePatients();

  Future<List<MedicationTimelineDose>> loadTimeline({
    required String patientId,
    required DateTime date,
  });

  Future<MarkedMedicationDose> markTaken({
    required String scheduleId,
    required DateTime scheduledDate,
  });
}
