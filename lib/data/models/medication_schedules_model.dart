// GENERATED CODE - DO NOT MODIFY BY HAND.
// Source table: medication_schedules

class MedicationSchedulesModel {
  final String id;
  final String? planId;
  final String reminderTime;
  final DateTime? createdAt;

  const MedicationSchedulesModel({
    required this.id,
    this.planId,
    required this.reminderTime,
    this.createdAt,
  });

  factory MedicationSchedulesModel.fromJson(
    Map<String, dynamic> json,
  ) {
    return MedicationSchedulesModel(
      id: json['id'] as String,
      planId: json['plan_id'] as String?,
      reminderTime: json['reminder_time'] as String,
      createdAt: json['created_at'] == null ? null : DateTime.parse(json['created_at'] as String),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'plan_id': planId,
      'reminder_time': reminderTime,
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
    if (planId != null) {
      json['plan_id'] = planId;
    }
    json['reminder_time'] = reminderTime;
    if (createdAt != null) {
      json['created_at'] = createdAt?.toIso8601String();
    }
    return json;
  }

  Map<String, dynamic> toUpdateJson({
    bool includeNulls = true,
  }) {
    final json = <String, dynamic>{};
    if (includeNulls || planId != null) {
      json['plan_id'] = planId;
    }
    json['reminder_time'] = reminderTime;
    if (includeNulls || createdAt != null) {
      json['created_at'] = createdAt?.toIso8601String();
    }
    return json;
  }

  MedicationSchedulesModel copyWith({
    Object? id = _unset,
    Object? planId = _unset,
    Object? reminderTime = _unset,
    Object? createdAt = _unset,
  }) {
    return MedicationSchedulesModel(
      id: id == _unset ? this.id : id as String,
      planId: planId == _unset ? this.planId : planId as String?,
      reminderTime: reminderTime == _unset ? this.reminderTime : reminderTime as String,
      createdAt: createdAt == _unset ? this.createdAt : createdAt as DateTime?,
    );
  }

  static const _unset = Object();
}
