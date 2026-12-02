import 'package:intl/intl.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../features/rx/medication_tasks.dart' show classifyDose, DoseOutcome;

/// Calendar fields in Vietnam, independent of the host/device timezone.
DateTime vietnamTime(DateTime instant) =>
    instant.toUtc().add(const Duration(hours: 7));
String reportDate(DateTime date) => DateFormat('yyyy-MM-dd').format(date);
String reportTime(DateTime instant) =>
    DateFormat('dd/MM/yyyy HH:mm:ss').format(vietnamTime(instant));

class HealthReportPeriod {
  final DateTime start;
  final DateTime end;
  HealthReportPeriod(DateTime start, DateTime end)
    : start = DateTime.utc(start.year, start.month, start.day),
      end = DateTime.utc(end.year, end.month, end.day) {
    if (this.end.isBefore(this.start)) {
      throw ArgumentError('Invalid report period');
    }
  }
  factory HealthReportPeriod.latest(DateTime now) {
    final day = vietnamTime(now);
    final end = DateTime.utc(day.year, day.month, day.day);
    return HealthReportPeriod(end.subtract(const Duration(days: 89)), end);
  }
  DateTime get from => start.subtract(const Duration(hours: 7));
  DateTime get until =>
      end.add(const Duration(days: 1)).subtract(const Duration(hours: 7));
  bool contains(String date) =>
      date.compareTo(reportDate(start)) >= 0 &&
      date.compareTo(reportDate(end)) <= 0;
  String get label =>
      '${DateFormat('dd/MM/yyyy').format(start)} – ${DateFormat('dd/MM/yyyy').format(end)}';
}

class ReportMedicine {
  final String id, name, dosage, instructions, startDate, endDate, status;
  const ReportMedicine({
    required this.id,
    required this.name,
    required this.dosage,
    required this.instructions,
    required this.startDate,
    required this.endDate,
    required this.status,
  });
  factory ReportMedicine.fromJson(Map<String, dynamic> row) {
    String text(Object? value) => value?.toString().trim() ?? '';
    final catalogue = row['commercial_drugs'] as Map?;
    final catalogueName = text(catalogue?['ten_thuoc']);
    final custom = text(row['custom_medicine_name']);
    final start = text(row['start_date']);
    final end = text(row['end_date']);
    if (DateTime.tryParse(start) == null || DateTime.tryParse(end) == null) {
      throw const FormatException('Invalid treatment dates');
    }
    return ReportMedicine(
      id: row['id'] as String,
      name: catalogueName.isNotEmpty
          ? catalogueName
          : custom.isNotEmpty
          ? custom
          : 'Thuốc không rõ / đã gỡ khỏi danh mục',
      dosage: text(row['dosage']),
      instructions: text(row['instructions']),
      startDate: start,
      endDate: end,
      status: row['status'] as String,
    );
  }
  String get endLabel => endDate == '9999-12-31'
      ? 'Dài hạn'
      : DateFormat('dd/MM/yyyy').format(DateTime.parse(endDate));
  String get statusLabel => switch (status) {
    'ACTIVE' => 'Đang dùng',
    'PAUSED' => 'Tạm dừng',
    'COMPLETED' => 'Đã kết thúc',
    'INACTIVE' => 'Đã ngừng',
    _ => status,
  };
}

class ReportDose {
  final String id, planId, scheduledDate, scheduledTime, storedStatus;
  final DateTime? takenAt;
  final DoseOutcome outcome;
  ReportDose({
    required this.id,
    required this.planId,
    required this.scheduledDate,
    required this.scheduledTime,
    required this.storedStatus,
    required this.takenAt,
    required DateTime generatedAt,
  }) : outcome = classifyDose(
         status: storedStatus,
         scheduledDate: scheduledDate,
         scheduledTime: scheduledTime,
         takenAt: takenAt?.toUtc().toIso8601String(),
         now: generatedAt,
       );
  String get label => switch (outcome) {
    DoseOutcome.onTime => 'Đúng giờ',
    DoseOutcome.late => 'Trễ',
    DoseOutcome.missed => 'Bỏ lỡ',
    DoseOutcome.skipped => 'Bỏ qua',
    DoseOutcome.upcoming => 'Chờ',
  };
}

class HealthReportMedications {
  final List<ReportMedicine> medicines;
  final List<ReportDose> doses;
  HealthReportMedications({
    required List<ReportMedicine> medicines,
    required List<ReportDose> doses,
  }) : medicines = List.unmodifiable(medicines),
       doses = List.unmodifiable(doses);
  factory HealthReportMedications.empty() =>
      HealthReportMedications(medicines: [], doses: []);
  int count(DoseOutcome outcome) =>
      doses.where((dose) => dose.outcome == outcome).length;
  int get taken => count(DoseOutcome.onTime) + count(DoseOutcome.late);
  int get denominator =>
      taken + count(DoseOutcome.missed) + count(DoseOutcome.skipped);
  String get adherence => denominator == 0
      ? 'Chưa đủ dữ liệu'
      : '${(taken * 100 / denominator).round()}%';
}

typedef ReportPageLoad =
    Future<List<Map<String, dynamic>>> Function(
      String table,
      int offset,
      int size,
    );

/// Offset advances by actual response length, even when the server caps below
/// the requested size. Only an empty page ends the read; no first-page cutoff.
Future<List<Map<String, dynamic>>> loadReportPages(
  String table,
  ReportPageLoad load,
) async {
  final rows = <Map<String, dynamic>>[];
  final seen = <String>{};
  while (true) {
    final page = await load(table, rows.length, 500);
    if (page.isEmpty) return rows;
    for (final row in page) {
      if (!seen.add(row['id'] as String)) {
        throw StateError('Report data changed during pagination; retry');
      }
      rows.add(row);
    }
  }
}

class HealthReportMedicationRepository {
  final SupabaseClient client;
  final ReportPageLoad? pageLoad;
  HealthReportMedicationRepository(this.client, {this.pageLoad});

  Future<HealthReportMedications> load({
    required String ownerId,
    required HealthReportPeriod period,
    required DateTime generatedAt,
  }) async {
    Future<List<Map<String, dynamic>>> page(
      String table,
      int offset,
      int size,
    ) async {
      if (pageLoad != null) return pageLoad!(table, offset, size);
      final List<Map<String, dynamic>> rows;
      if (table == 'medication_plans') {
        rows = await client
            .from(table)
            .select(
              'id, patient_id, custom_medicine_name, dosage, instructions, start_date, end_date, status, commercial_drugs(ten_thuoc)',
            )
            .eq('patient_id', ownerId)
            .order('id')
            .range(offset, offset + size - 1);
      } else if (table == 'medication_schedules') {
        rows = await client
            .from(table)
            .select('id, plan_id, medication_plans!inner(patient_id)')
            .eq('medication_plans.patient_id', ownerId)
            .order('id')
            .range(offset, offset + size - 1);
      } else {
        rows = await client
            .from(table)
            .select(
              'id, schedule_id, scheduled_date, scheduled_time, status, taken_at, medication_schedules!inner(medication_plans!inner(patient_id))',
            )
            .eq('medication_schedules.medication_plans.patient_id', ownerId)
            .gte('scheduled_date', reportDate(period.start))
            .lte('scheduled_date', reportDate(period.end))
            .order('scheduled_date')
            .order('scheduled_time')
            .order('id')
            .range(offset, offset + size - 1);
      }
      return rows;
    }

    final plans = await loadReportPages('medication_plans', page);
    final schedules = await loadReportPages('medication_schedules', page);
    final logs = await loadReportPages('medication_logs', page);
    final medicines = <String, ReportMedicine>{};
    for (final plan in plans) {
      if (plan['patient_id'] != ownerId) {
        throw StateError('Foreign report plan');
      }
      final medicine = ReportMedicine.fromJson(plan);
      medicines[medicine.id] = medicine;
    }
    final schedulePlans = <String, String>{};
    for (final schedule in schedules) {
      final planId = schedule['plan_id'] as String;
      if (!medicines.containsKey(planId)) {
        throw StateError('Missing owned plan');
      }
      schedulePlans[schedule['id'] as String] = planId;
    }
    final doses = <ReportDose>[];
    for (final log in logs) {
      final planId = schedulePlans[log['schedule_id']];
      final date = log['scheduled_date'] as String;
      final time = log['scheduled_time'] as String;
      if (planId == null ||
          DateTime.tryParse(date) == null ||
          !RegExp(r'^\d{2}:\d{2}(:\d{2}(\.\d+)?)?$').hasMatch(time) ||
          !['TAKEN', 'MISSED', 'SKIPPED', 'PENDING'].contains(log['status'])) {
        throw const FormatException('Incomplete medication history');
      }
      if (!period.contains(date)) continue;
      // An invalid/missing taken_at retains classifyDose's established fallback;
      // it is printed as unknown, never replaced with a synthetic time.
      doses.add(
        ReportDose(
          id: log['id'] as String,
          planId: planId,
          scheduledDate: date,
          scheduledTime: time,
          storedStatus: log['status'] as String,
          takenAt: DateTime.tryParse(log['taken_at']?.toString() ?? ''),
          generatedAt: generatedAt,
        ),
      );
    }
    doses.sort(
      (a, b) => '${a.scheduledDate} ${a.scheduledTime} ${a.id}'.compareTo(
        '${b.scheduledDate} ${b.scheduledTime} ${b.id}',
      ),
    );
    final historyPlans = doses.map((dose) => dose.planId).toSet();
    final included =
        medicines.values
            .where(
              (plan) =>
                  historyPlans.contains(plan.id) ||
                  (plan.status != 'INACTIVE' &&
                      plan.startDate.compareTo(reportDate(period.end)) <= 0 &&
                      plan.endDate.compareTo(reportDate(period.start)) >= 0),
            )
            .toList()
          ..sort((a, b) {
            final name = a.name.compareTo(b.name);
            return name == 0 ? a.id.compareTo(b.id) : name;
          });
    return HealthReportMedications(medicines: included, doses: doses);
  }
}
