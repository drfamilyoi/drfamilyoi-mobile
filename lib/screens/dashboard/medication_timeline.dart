enum MedicationDoseState { taken, due, upcoming, missed }

class DashboardPatient {
  final String id;
  final String displayName;
  final String? avatarUrl;
  final String relationship;
  final bool canEdit;
  final bool isSelf;

  const DashboardPatient({
    required this.id,
    required this.displayName,
    this.avatarUrl,
    required this.relationship,
    required this.canEdit,
    required this.isSelf,
  });

  factory DashboardPatient.fromJson(Map<String, dynamic> json) =>
      DashboardPatient(
        id: json['patient_id'] as String,
        displayName:
            (json['display_name'] as String?)?.trim().isNotEmpty == true
            ? (json['display_name'] as String).trim()
            : 'Người dùng',
        avatarUrl: json['avatar_url'] as String?,
        relationship: (json['relationship'] as String?) ?? '',
        canEdit: json['can_edit'] as bool? ?? false,
        isSelf: json['is_self'] as bool? ?? false,
      );
}

class MedicationTimelineDose {
  final String scheduleId;
  final String patientId;
  final DateTime scheduledAt;
  final String medicineName;
  final String dosage;
  final String? instructions;
  final String? logId;
  final String? logStatus;
  final DateTime? takenAt;
  final bool canEdit;

  const MedicationTimelineDose({
    required this.scheduleId,
    required this.patientId,
    required this.scheduledAt,
    required this.medicineName,
    required this.dosage,
    this.instructions,
    this.logId,
    this.logStatus,
    this.takenAt,
    required this.canEdit,
  });

  factory MedicationTimelineDose.fromJson(Map<String, dynamic> json) {
    final date = DateTime.parse(json['scheduled_date'] as String);
    final timeParts = (json['scheduled_time'] as String).split(':');
    return MedicationTimelineDose(
      scheduleId: json['schedule_id'] as String,
      patientId: json['patient_id'] as String,
      scheduledAt: DateTime(
        date.year,
        date.month,
        date.day,
        int.parse(timeParts[0]),
        int.parse(timeParts[1]),
        timeParts.length > 2 ? double.parse(timeParts[2]).floor() : 0,
      ),
      medicineName: (json['medicine_name'] as String?) ?? 'Thuốc chưa đặt tên',
      dosage: (json['dosage'] as String?) ?? '',
      instructions: json['instructions'] as String?,
      logId: json['log_id'] as String?,
      logStatus: json['log_status'] as String?,
      takenAt: json['taken_at'] == null
          ? null
          : DateTime.parse(json['taken_at'] as String).toLocal(),
      canEdit: json['can_edit'] as bool? ?? false,
    );
  }

  MedicationDoseState stateAt(
    DateTime now, {
    Duration dueWindow = const Duration(minutes: 30),
  }) {
    if (takenAt != null || logStatus?.toUpperCase() == 'TAKEN') {
      return MedicationDoseState.taken;
    }
    if (now.isBefore(scheduledAt)) return MedicationDoseState.upcoming;
    if (now.difference(scheduledAt) <= dueWindow) {
      return MedicationDoseState.due;
    }
    return MedicationDoseState.missed;
  }

  MedicationTimelineDose copyWith({
    String? logId,
    String? logStatus,
    DateTime? takenAt,
  }) => MedicationTimelineDose(
    scheduleId: scheduleId,
    patientId: patientId,
    scheduledAt: scheduledAt,
    medicineName: medicineName,
    dosage: dosage,
    instructions: instructions,
    logId: logId ?? this.logId,
    logStatus: logStatus ?? this.logStatus,
    takenAt: takenAt ?? this.takenAt,
    canEdit: canEdit,
  );
}

class MarkedMedicationDose {
  final String logId;
  final String status;
  final DateTime takenAt;

  const MarkedMedicationDose({
    required this.logId,
    required this.status,
    required this.takenAt,
  });

  factory MarkedMedicationDose.fromJson(Map<String, dynamic> json) =>
      MarkedMedicationDose(
        logId: json['log_id'] as String,
        status: json['log_status'] as String,
        takenAt: DateTime.parse(json['taken_at'] as String).toLocal(),
      );
}
