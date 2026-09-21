// GENERATED CODE - DO NOT MODIFY BY HAND.
// Source table: reports

class ReportsModel {
  final String id;
  final String? reporterId;
  final String? sessionId;
  final String reason;
  final String? status;
  final String? adminNotes;
  final DateTime? createdAt;

  const ReportsModel({
    required this.id,
    this.reporterId,
    this.sessionId,
    required this.reason,
    this.status,
    this.adminNotes,
    this.createdAt,
  });

  factory ReportsModel.fromJson(
    Map<String, dynamic> json,
  ) {
    return ReportsModel(
      id: json['id'] as String,
      reporterId: json['reporter_id'] as String?,
      sessionId: json['session_id'] as String?,
      reason: json['reason'] as String,
      status: json['status'] as String?,
      adminNotes: json['admin_notes'] as String?,
      createdAt: json['created_at'] == null ? null : DateTime.parse(json['created_at'] as String),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'reporter_id': reporterId,
      'session_id': sessionId,
      'reason': reason,
      'status': status,
      'admin_notes': adminNotes,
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
    if (reporterId != null) {
      json['reporter_id'] = reporterId;
    }
    if (sessionId != null) {
      json['session_id'] = sessionId;
    }
    json['reason'] = reason;
    if (status != null) {
      json['status'] = status;
    }
    if (adminNotes != null) {
      json['admin_notes'] = adminNotes;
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
    if (includeNulls || reporterId != null) {
      json['reporter_id'] = reporterId;
    }
    if (includeNulls || sessionId != null) {
      json['session_id'] = sessionId;
    }
    json['reason'] = reason;
    if (includeNulls || status != null) {
      json['status'] = status;
    }
    if (includeNulls || adminNotes != null) {
      json['admin_notes'] = adminNotes;
    }
    if (includeNulls || createdAt != null) {
      json['created_at'] = createdAt?.toIso8601String();
    }
    return json;
  }

  ReportsModel copyWith({
    Object? id = _unset,
    Object? reporterId = _unset,
    Object? sessionId = _unset,
    Object? reason = _unset,
    Object? status = _unset,
    Object? adminNotes = _unset,
    Object? createdAt = _unset,
  }) {
    return ReportsModel(
      id: id == _unset ? this.id : id as String,
      reporterId: reporterId == _unset ? this.reporterId : reporterId as String?,
      sessionId: sessionId == _unset ? this.sessionId : sessionId as String?,
      reason: reason == _unset ? this.reason : reason as String,
      status: status == _unset ? this.status : status as String?,
      adminNotes: adminNotes == _unset ? this.adminNotes : adminNotes as String?,
      createdAt: createdAt == _unset ? this.createdAt : createdAt as DateTime?,
    );
  }

  static const _unset = Object();
}
