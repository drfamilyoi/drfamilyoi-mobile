// GENERATED CODE - DO NOT MODIFY BY HAND.
// Source table: medication_logs

class MedicationLogsModel {
  final String id;
  final String? scheduleId;
  final DateTime scheduledDate;
  final String scheduledTime;
  final String? status;
  final DateTime? takenAt;
  final String? notes;
  final DateTime? createdAt;

  const MedicationLogsModel({
    required this.id,
    this.scheduleId,
    required this.scheduledDate,
    required this.scheduledTime,
    this.status,
    this.takenAt,
    this.notes,
    this.createdAt,
  });

  factory MedicationLogsModel.fromJson(
    Map<String, dynamic> json,
  ) {
    return MedicationLogsModel(
      id: json['id'] as String,
      scheduleId: json['schedule_id'] as String?,
      scheduledDate: DateTime.parse(json['scheduled_date'] as String),
      scheduledTime: json['scheduled_time'] as String,
      status: json['status'] as String?,
      takenAt: json['taken_at'] == null ? null : DateTime.parse(json['taken_at'] as String),
      notes: json['notes'] as String?,
      createdAt: json['created_at'] == null ? null : DateTime.parse(json['created_at'] as String),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'schedule_id': scheduleId,
      'scheduled_date': scheduledDate?.toIso8601String(),
      'scheduled_time': scheduledTime,
      'status': status,
      'taken_at': takenAt?.toIso8601String(),
      'notes': notes,
      'created_at': createdAt?.toIso8601String(),
    };
  }

  Map<String, dynamic> toInsertJson({
    bool includeId = false,
  }) {
    final json = <String, dynamic>{};
    if (includeId) {
      json['id'] = id;
    }
    if (scheduleId != null) {
      json['schedule_id'] = scheduleId;
    }
    json['scheduled_date'] = scheduledDate?.toIso8601String();
    json['scheduled_time'] = scheduledTime;
    if (status != null) {
      json['status'] = status;
    }
    if (takenAt != null) {
      json['taken_at'] = takenAt?.toIso8601String();
    }
    if (notes != null) {
      json['notes'] = notes;
    }
    if (createdAt != null) {
      json['created_at'] = createdAt?.toIso8601String();
    }
    return json;
  }

  Map<String, dynamic> toUpdateJson({
    bool includeNulls = true,
  }) {
    final json = <String, dynamic>{};
    if (includeNulls || scheduleId != null) {
      json['schedule_id'] = scheduleId;
    }
    json['scheduled_date'] = scheduledDate?.toIso8601String();
    json['scheduled_time'] = scheduledTime;
    if (includeNulls || status != null) {
      json['status'] = status;
    }
    if (includeNulls || takenAt != null) {
      json['taken_at'] = takenAt?.toIso8601String();
    }
    if (includeNulls || notes != null) {
      json['notes'] = notes;
    }
    if (includeNulls || createdAt != null) {
      json['created_at'] = createdAt?.toIso8601String();
    }
    return json;
  }

  MedicationLogsModel copyWith({
    Object? id = _unset,
    Object? scheduleId = _unset,
    Object? scheduledDate = _unset,
    Object? scheduledTime = _unset,
    Object? status = _unset,
    Object? takenAt = _unset,
    Object? notes = _unset,
    Object? createdAt = _unset,
  }) {
    return MedicationLogsModel(
      id: id == _unset ? this.id : id as String,
      scheduleId: scheduleId == _unset ? this.scheduleId : scheduleId as String?,
      scheduledDate: scheduledDate == _unset ? this.scheduledDate : scheduledDate as DateTime,
      scheduledTime: scheduledTime == _unset ? this.scheduledTime : scheduledTime as String,
      status: status == _unset ? this.status : status as String?,
      takenAt: takenAt == _unset ? this.takenAt : takenAt as DateTime?,
      notes: notes == _unset ? this.notes : notes as String?,
      createdAt: createdAt == _unset ? this.createdAt : createdAt as DateTime?,
    );
  }

  static const _unset = Object();
}
