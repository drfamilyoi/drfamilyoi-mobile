import 'dart:async';

import 'package:drfamilyoi_mobile_pharmacist/screens/dashboard/dashboard_controller.dart';
import 'package:drfamilyoi_mobile_pharmacist/screens/dashboard/dashboard_repository.dart';
import 'package:drfamilyoi_mobile_pharmacist/screens/dashboard/dashboard_view.dart';
import 'package:drfamilyoi_mobile_pharmacist/screens/dashboard/fake_dashboard_repository.dart';
import 'package:drfamilyoi_mobile_pharmacist/screens/dashboard/medication_timeline.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final now = DateTime(2026, 10, 3, 12, 10);
  const self = DashboardPatient(
    id: 'self',
    displayName: 'Nguyễn An',
    relationship: 'Bản thân',
    canEdit: true,
    isSelf: true,
  );
  const editablePatient = DashboardPatient(
    id: 'patient-edit',
    displayName: 'Trần Bình',
    relationship: 'Bố',
    canEdit: true,
    isSelf: false,
  );
  const viewOnlyPatient = DashboardPatient(
    id: 'patient-view',
    displayName: 'Lê Chi',
    relationship: 'Mẹ',
    canEdit: false,
    isSelf: false,
  );

  MedicationTimelineDose dose({
    String scheduleId = 'dose-1',
    String patientId = 'self',
    int hour = 12,
    int minute = 0,
    bool canEdit = true,
    String? status,
    DateTime? takenAt,
  }) => MedicationTimelineDose(
    scheduleId: scheduleId,
    patientId: patientId,
    scheduledAt: DateTime(2026, 10, 3, hour, minute),
    medicineName: 'Metformin',
    dosage: '1 viên',
    instructions: 'Sau ăn',
    logStatus: status,
    takenAt: takenAt,
    canEdit: canEdit,
  );

  group('timeline parsing and status', () {
    test('parses RPC rows including a future dose without a log', () {
      final parsed = MedicationTimelineDose.fromJson({
        'schedule_id': 'schedule-1',
        'patient_id': 'patient-1',
        'scheduled_date': '2026-10-03',
        'scheduled_time': '19:30:00',
        'medicine_name': 'Amlodipine',
        'dosage': '5 mg',
        'instructions': 'Sau ăn',
        'log_id': null,
        'log_status': null,
        'taken_at': null,
        'can_edit': true,
      });

      expect(parsed.scheduledAt, DateTime(2026, 10, 3, 19, 30));
      expect(parsed.logId, isNull);
      expect(parsed.stateAt(now), MedicationDoseState.upcoming);
    });

    test('calculates taken, due, upcoming, and missed states', () {
      expect(dose(takenAt: now).stateAt(now), MedicationDoseState.taken);
      expect(dose().stateAt(now), MedicationDoseState.due);
      expect(dose(hour: 13).stateAt(now), MedicationDoseState.upcoming);
      expect(dose(hour: 10).stateAt(now), MedicationDoseState.missed);
    });
  });

  group('repository fake and controller authorization', () {
    test(
      'returns a complete day including future doses without logs',
      () async {
        final repository = FakeDashboardRepository(
          patients: const [self],
          timelines: {
            self.id: [dose(hour: 7, status: 'TAKEN'), dose(hour: 19)],
          },
        );

        final result = await repository.loadTimeline(
          patientId: self.id,
          date: now,
        );
        expect(result, hasLength(2));
        expect(result.last.logId, isNull);
        expect(result.last.stateAt(now), MedicationDoseState.upcoming);
      },
    );

    test(
      'defaults caregiver to self and can select exactly one patient',
      () async {
        final repository = FakeDashboardRepository(
          patients: const [self, editablePatient],
          timelines: {
            self.id: [dose(scheduleId: 'mine')],
            editablePatient.id: [
              dose(scheduleId: 'theirs', patientId: editablePatient.id),
            ],
          },
        );
        final controller = DashboardController(repository, now: () => now);
        await controller.load();
        expect(controller.selectedPatient, self);
        expect(controller.doses.single.scheduleId, 'mine');

        await controller.selectPatient(editablePatient.id);
        expect(controller.selectedPatient, editablePatient);
        expect(controller.doses.single.patientId, editablePatient.id);
      },
    );

    test('view-only caregiver cannot mark taken', () async {
      final blocked = dose(patientId: viewOnlyPatient.id, canEdit: false);
      final repository = FakeDashboardRepository(
        patients: const [self, viewOnlyPatient],
        timelines: {
          self.id: [],
          viewOnlyPatient.id: [blocked],
        },
      );
      final controller = DashboardController(repository, now: () => now);
      await controller.load();
      await controller.selectPatient(viewOnlyPatient.id);

      expect(await controller.markTaken(blocked), isFalse);
      expect(repository.markCalls, 0);
    });

    test(
      'editable caregiver marks idempotently without another dose row',
      () async {
        final editable = dose(patientId: editablePatient.id);
        final repository = FakeDashboardRepository(
          patients: const [self, editablePatient],
          timelines: {
            self.id: [],
            editablePatient.id: [editable],
          },
        );
        final first = await repository.markTaken(
          scheduleId: editable.scheduleId,
          scheduledDate: editable.scheduledAt,
        );
        final second = await repository.markTaken(
          scheduleId: editable.scheduleId,
          scheduledDate: editable.scheduledAt,
        );

        expect(first.logId, second.logId);
        expect(repository.timelines[editablePatient.id], hasLength(1));
      },
    );

    test('rejects an unauthorized patient id', () async {
      final repository = FakeDashboardRepository(
        patients: const [self],
        timelines: {self.id: []},
      );
      expect(
        () => repository.loadTimeline(patientId: 'stranger', date: now),
        throwsA(isA<StateError>()),
      );
    });

    test('optimistic update rolls back when persistence fails', () async {
      final item = dose();
      final repository = FakeDashboardRepository(
        patients: const [self],
        timelines: {
          self.id: [item],
        },
        markFailure: StateError('Mất kết nối'),
      );
      final controller = DashboardController(repository, now: () => now);
      await controller.load();

      final future = controller.markTaken(item);
      expect(controller.doses.single.stateAt(now), MedicationDoseState.taken);
      expect(await future, isFalse);
      expect(controller.doses.single.stateAt(now), MedicationDoseState.due);
      expect(controller.actionError, contains('Mất kết nối'));
    });

    test('duplicate tap is ignored while the first save is pending', () async {
      final repository = _BlockingRepository(self, dose());
      final controller = DashboardController(repository, now: () => now);
      await controller.load();

      final first = controller.markTaken(controller.doses.single);
      final second = controller.markTaken(controller.doses.single);
      expect(await second, isFalse);
      expect(repository.markCalls, 1);
      repository.complete();
      expect(await first, isTrue);
    });
  });

  group('dashboard view states', () {
    Future<void> pumpDashboard(
      WidgetTester tester,
      DashboardRepository repository,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          home: DashboardView(repository: repository, now: () => now),
        ),
      );
    }

    testWidgets('shows loading then empty state', (tester) async {
      final repository = _DelayedLoadRepository(self);
      await pumpDashboard(tester, repository);
      expect(find.byKey(const Key('dashboard-loading')), findsOneWidget);
      repository.completeLoad();
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('dashboard-empty')), findsOneWidget);
    });

    testWidgets('shows load error and retry recovers', (tester) async {
      final repository = FakeDashboardRepository(
        patients: const [self],
        timelines: {self.id: []},
        loadFailure: StateError('Máy chủ bận'),
      );
      await pumpDashboard(tester, repository);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('dashboard-error')), findsOneWidget);

      repository.loadFailure = null;
      await tester.tap(find.byKey(const Key('dashboard-retry')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('dashboard-empty')), findsOneWidget);
    });

    testWidgets('caregiver selects patient and view-only action is hidden', (
      tester,
    ) async {
      final repository = FakeDashboardRepository(
        patients: const [self, viewOnlyPatient],
        timelines: {
          self.id: [],
          viewOnlyPatient.id: [
            dose(patientId: viewOnlyPatient.id, canEdit: false),
          ],
        },
      );
      await pumpDashboard(tester, repository);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('patient-selector')));
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('Lê Chi').last);
      await tester.pumpAndSettle();

      expect(find.text('Metformin'), findsOneWidget);
      expect(find.byKey(const Key('view-only-access')), findsOneWidget);
      expect(find.byKey(const Key('take-dose-1')), findsNothing);
    });

    testWidgets('mark taken updates the UI immediately', (tester) async {
      final repository = _BlockingRepository(self, dose());
      await pumpDashboard(tester, repository);
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('take-dose-1')));
      await tester.pump();
      expect(find.text('ĐÃ UỐNG'), findsOneWidget);
      expect(repository.markCalls, 1);
      repository.complete();
      await tester.pumpAndSettle();
      expect(find.text('ĐÃ UỐNG'), findsOneWidget);
    });

    testWidgets('pull to refresh reloads the selected patient', (tester) async {
      final repository = _CountingRepository(self);
      await pumpDashboard(tester, repository);
      await tester.pumpAndSettle();
      expect(repository.timelineLoads, 1);

      await tester.drag(
        find.byKey(const Key('dashboard-refresh')),
        const Offset(0, 350),
      );
      await tester.pumpAndSettle();
      expect(repository.timelineLoads, 2);
    });
  });
}

class _BlockingRepository implements DashboardRepository {
  final DashboardPatient patient;
  final MedicationTimelineDose dose;
  final Completer<MarkedMedicationDose> _save = Completer();
  int markCalls = 0;

  _BlockingRepository(this.patient, this.dose);

  @override
  Future<List<DashboardPatient>> loadAccessiblePatients() async => [patient];

  @override
  Future<List<MedicationTimelineDose>> loadTimeline({
    required String patientId,
    required DateTime date,
  }) async => [dose];

  @override
  Future<MarkedMedicationDose> markTaken({
    required String scheduleId,
    required DateTime scheduledDate,
  }) {
    markCalls++;
    return _save.future;
  }

  void complete() => _save.complete(
    MarkedMedicationDose(
      logId: 'saved-log',
      status: 'TAKEN',
      takenAt: DateTime(2026, 10, 3, 12, 11),
    ),
  );
}

class _DelayedLoadRepository implements DashboardRepository {
  final DashboardPatient patient;
  final Completer<List<DashboardPatient>> _load = Completer();

  _DelayedLoadRepository(this.patient);

  void completeLoad() => _load.complete([patient]);

  @override
  Future<List<DashboardPatient>> loadAccessiblePatients() => _load.future;

  @override
  Future<List<MedicationTimelineDose>> loadTimeline({
    required String patientId,
    required DateTime date,
  }) async => [];

  @override
  Future<MarkedMedicationDose> markTaken({
    required String scheduleId,
    required DateTime scheduledDate,
  }) => throw UnimplementedError();
}

class _CountingRepository implements DashboardRepository {
  final DashboardPatient patient;
  int timelineLoads = 0;

  _CountingRepository(this.patient);

  @override
  Future<List<DashboardPatient>> loadAccessiblePatients() async => [patient];

  @override
  Future<List<MedicationTimelineDose>> loadTimeline({
    required String patientId,
    required DateTime date,
  }) async {
    timelineLoads++;
    return [];
  }

  @override
  Future<MarkedMedicationDose> markTaken({
    required String scheduleId,
    required DateTime scheduledDate,
  }) => throw UnimplementedError();
}
