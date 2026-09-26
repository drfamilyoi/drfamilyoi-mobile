// GENERATED CODE - DO NOT MODIFY BY HAND.
// Source table: family_relationships

class FamilyRelationshipsModel {
  final String id;
  final String? caregiverId;
  final String? patientId;
  final String? relationship;
  final bool? canEdit;
  final DateTime? createdAt;
  final bool? leaveRequested;

  const FamilyRelationshipsModel({
    required this.id,
    this.caregiverId,
    this.patientId,
    this.relationship,
    this.canEdit,
    this.createdAt,
    this.leaveRequested,
  });

  factory FamilyRelationshipsModel.fromJson(
    Map<String, dynamic> json,
  ) {
    return FamilyRelationshipsModel(
      id: json['id'] as String,
      caregiverId: json['caregiver_id'] as String?,
      patientId: json['patient_id'] as String?,
      relationship: json['relationship'] as String?,
      canEdit: json['can_edit'] as bool?,
      createdAt: json['created_at'] == null ? null : DateTime.parse(json['created_at'] as String),
      leaveRequested: json['leave_requested'] as bool?,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'caregiver_id': caregiverId,
      'patient_id': patientId,
      'relationship': relationship,
      'can_edit': canEdit,
      'created_at': createdAt?.toIso8601String(),
      'leave_requested': leaveRequested,
    };
  }

  Map<String, dynamic> toInsertJson({
    bool includeId = false,
  }) {
    final json = <String, dynamic>{};
    if (includeId) {
      json['id'] = id;
    }
    if (caregiverId != null) {
      json['caregiver_id'] = caregiverId;
    }
    if (patientId != null) {
      json['patient_id'] = patientId;
    }
    if (relationship != null) {
      json['relationship'] = relationship;
    }
    if (canEdit != null) {
      json['can_edit'] = canEdit;
    }
    if (createdAt != null) {
      json['created_at'] = createdAt?.toIso8601String();
    }
    if (leaveRequested != null) {
      json['leave_requested'] = leaveRequested;
    }
    return json;
  }

  Map<String, dynamic> toUpdateJson({
    bool includeNulls = true,
  }) {
    final json = <String, dynamic>{};
    if (includeNulls || caregiverId != null) {
      json['caregiver_id'] = caregiverId;
    }
    if (includeNulls || patientId != null) {
      json['patient_id'] = patientId;
    }
    if (includeNulls || relationship != null) {
      json['relationship'] = relationship;
    }
    if (includeNulls || canEdit != null) {
      json['can_edit'] = canEdit;
    }
    if (includeNulls || createdAt != null) {
      json['created_at'] = createdAt?.toIso8601String();
    }
    if (includeNulls || leaveRequested != null) {
      json['leave_requested'] = leaveRequested;
    }
    return json;
  }

  FamilyRelationshipsModel copyWith({
    Object? id = _unset,
    Object? caregiverId = _unset,
    Object? patientId = _unset,
    Object? relationship = _unset,
    Object? canEdit = _unset,
    Object? createdAt = _unset,
    Object? leaveRequested = _unset,
  }) {
    return FamilyRelationshipsModel(
      id: id == _unset ? this.id : id as String,
      caregiverId: caregiverId == _unset ? this.caregiverId : caregiverId as String?,
      patientId: patientId == _unset ? this.patientId : patientId as String?,
      relationship: relationship == _unset ? this.relationship : relationship as String?,
      canEdit: canEdit == _unset ? this.canEdit : canEdit as bool?,
      createdAt: createdAt == _unset ? this.createdAt : createdAt as DateTime?,
      leaveRequested: leaveRequested == _unset ? this.leaveRequested : leaveRequested as bool?,
    );
  }

  static const _unset = Object();
}
