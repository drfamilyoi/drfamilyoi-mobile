import 'dashboard_repository.dart';
import 'medication_timeline.dart';

/// Deterministic local data for widget tests and unconfigured developer builds.
class FakeDashboardRepository implements DashboardRepository {
  final List<DashboardPatient> patients;
  final Map<String, List<MedicationTimelineDose>> timelines;
  final Set<String> rejectedPatients;
  Object? loadFailure;
  Object? markFailure;
  int markCalls = 0;

  FakeDashboardRepository({
    required this.patients,
    required this.timelines,
    this.rejectedPatients = const {},
    this.loadFailure,
    this.markFailure,
  });

  factory FakeDashboardRepository.demo({DateTime Function()? now}) {
    final current = (now ?? DateTime.now)();
    final day = DateTime(current.year, current.month, current.day);
    const self = DashboardPatient(
      id: 'local-self',
      displayName: 'Nguyễn An',
      relationship: 'Bản thân',
      canEdit: true,
      isSelf: true,
    );
    return FakeDashboardRepository(
      patients: const [self],
      timelines: {
        self.id: [
          MedicationTimelineDose(
            scheduleId: 'local-morning',
            patientId: self.id,
            scheduledAt: day.add(const Duration(hours: 7)),
            medicineName: 'Metformin 500mg',
            dosage: '1 viên',
            instructions: 'Sau bữa sáng',
            logId: 'local-log',
            logStatus: 'TAKEN',
            takenAt: day.add(const Duration(hours: 7, minutes: 4)),
            canEdit: true,
          ),
          MedicationTimelineDose(
            scheduleId: 'local-noon',
            patientId: self.id,
            scheduledAt: day.add(const Duration(hours: 12)),
            medicineName: 'Vitamin D3',
            dosage: '1 viên',
            instructions: 'Sau bữa trưa',
            canEdit: true,
          ),
          MedicationTimelineDose(
            scheduleId: 'local-evening',
            patientId: self.id,
            scheduledAt: day.add(const Duration(hours: 19)),
            medicineName: 'Metformin 500mg',
            dosage: '1 viên',
            instructions: 'Sau bữa tối',
            canEdit: true,
          ),
        ],
      },
    );
  }

  @override
  Future<List<DashboardPatient>> loadAccessiblePatients() async {
    if (loadFailure != null) throw loadFailure!;
    return List.unmodifiable(patients);
  }

  @override
  Future<List<MedicationTimelineDose>> loadTimeline({
    required String patientId,
    required DateTime date,
  }) async {
    if (loadFailure != null) throw loadFailure!;
    if (rejectedPatients.contains(patientId) ||
        !patients.any((patient) => patient.id == patientId)) {
      throw StateError('Không có quyền xem người dùng này.');
    }
    return List.unmodifiable(timelines[patientId] ?? const []);
  }

  @override
  Future<MarkedMedicationDose> markTaken({
    required String scheduleId,
    required DateTime scheduledDate,
  }) async {
    markCalls++;
    if (markFailure != null) throw markFailure!;
    final existing = timelines.values
        .expand((items) => items)
        .where((dose) => dose.scheduleId == scheduleId)
        .single;
    if (!existing.canEdit) throw StateError('Bạn chỉ có quyền xem lịch thuốc.');
    final takenAt =
        existing.takenAt ?? scheduledDate.add(const Duration(hours: 12));
    final marked = existing.copyWith(
      logId: existing.logId ?? 'fake-$scheduleId',
      logStatus: 'TAKEN',
      takenAt: takenAt,
    );
    final list = timelines[existing.patientId]!;
    list[list.indexWhere((dose) => dose.scheduleId == scheduleId)] = marked;
    return MarkedMedicationDose(
      logId: marked.logId!,
      status: 'TAKEN',
      takenAt: takenAt,
    );
  }
}
