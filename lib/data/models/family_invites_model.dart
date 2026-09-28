// GENERATED CODE - DO NOT MODIFY BY HAND.
// Source table: family_invites

class FamilyInvitesModel {
  final String id;
  final String caregiverId;
  final String token;
  final String? status;
  final DateTime expiresAt;
  final DateTime? createdAt;

  const FamilyInvitesModel({
    required this.id,
    required this.caregiverId,
    required this.token,
    this.status,
    required this.expiresAt,
    this.createdAt,
  });

  factory FamilyInvitesModel.fromJson(
    Map<String, dynamic> json,
  ) {
    return FamilyInvitesModel(
      id: json['id'] as String,
      caregiverId: json['caregiver_id'] as String,
      token: json['token'] as String,
      status: json['status'] as String?,
      expiresAt: DateTime.parse(json['expires_at'] as String),
      createdAt: json['created_at'] == null ? null : DateTime.parse(json['created_at'] as String),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'caregiver_id': caregiverId,
      'token': token,
      'status': status,
      'expires_at': expiresAt?.toIso8601String(),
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
    json['caregiver_id'] = caregiverId;
    json['token'] = token;
    if (status != null) {
      json['status'] = status;
    }
    json['expires_at'] = expiresAt?.toIso8601String();
    if (createdAt != null) {
      json['created_at'] = createdAt?.toIso8601String();
    }
    return json;
  }

  Map<String, dynamic> toUpdateJson({
    bool includeNulls = true,
  }) {
    final json = <String, dynamic>{};
    json['caregiver_id'] = caregiverId;
    json['token'] = token;
    if (includeNulls || status != null) {
      json['status'] = status;
    }
    json['expires_at'] = expiresAt?.toIso8601String();
    if (includeNulls || createdAt != null) {
      json['created_at'] = createdAt?.toIso8601String();
    }
    return json;
  }

  FamilyInvitesModel copyWith({
    Object? id = _unset,
    Object? caregiverId = _unset,
    Object? token = _unset,
    Object? status = _unset,
    Object? expiresAt = _unset,
    Object? createdAt = _unset,
  }) {
    return FamilyInvitesModel(
      id: id == _unset ? this.id : id as String,
      caregiverId: caregiverId == _unset ? this.caregiverId : caregiverId as String,
      token: token == _unset ? this.token : token as String,
      status: status == _unset ? this.status : status as String?,
      expiresAt: expiresAt == _unset ? this.expiresAt : expiresAt as DateTime,
      createdAt: createdAt == _unset ? this.createdAt : createdAt as DateTime?,
    );
  }

  static const _unset = Object();
}
