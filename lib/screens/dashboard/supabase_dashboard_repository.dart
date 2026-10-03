import 'package:supabase_flutter/supabase_flutter.dart';

import 'dashboard_repository.dart';
import 'medication_timeline.dart';

class SupabaseDashboardRepository implements DashboardRepository {
  final SupabaseClient client;

  const SupabaseDashboardRepository(this.client);

  @override
  Future<List<DashboardPatient>> loadAccessiblePatients() async {
    _requireUser();
    final rows = await client.rpc('get_accessible_patients') as List;
    return rows
        .map((row) => DashboardPatient.fromJson(Map<String, dynamic>.from(row)))
        .toList(growable: false);
  }

  @override
  Future<List<MedicationTimelineDose>> loadTimeline({
    required String patientId,
    required DateTime date,
  }) async {
    _requireUser();
    final rows =
        await client.rpc(
              'get_daily_medication_timeline',
              params: {'p_patient_id': patientId, 'p_date': _date(date)},
            )
            as List;
    return rows
        .map(
          (row) =>
              MedicationTimelineDose.fromJson(Map<String, dynamic>.from(row)),
        )
        .toList(growable: false);
  }

  @override
  Future<MarkedMedicationDose> markTaken({
    required String scheduleId,
    required DateTime scheduledDate,
  }) async {
    _requireUser();
    final result = await client.rpc(
      'mark_medication_taken',
      params: {
        'p_schedule_id': scheduleId,
        'p_scheduled_date': _date(scheduledDate),
      },
    );
    final rows = result as List;
    if (rows.isEmpty) throw StateError('Không thể ghi nhận liều thuốc.');
    return MarkedMedicationDose.fromJson(
      Map<String, dynamic>.from(rows.single),
    );
  }

  void _requireUser() {
    if (client.auth.currentUser == null) {
      throw const AuthException('Vui lòng đăng nhập để xem lịch thuốc.');
    }
  }

  String _date(DateTime value) =>
      '${value.year.toString().padLeft(4, '0')}-'
      '${value.month.toString().padLeft(2, '0')}-'
      '${value.day.toString().padLeft(2, '0')}';
}
