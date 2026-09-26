// GENERATED CODE - DO NOT MODIFY BY HAND.
// Source table: consultation_sessions

class ConsultationSessionsModel {
  final String id;
  final String? patientId;
  final String? pharmacistId;
  final String? topic;
  final String? status;
  final int? rating;
  final String? feedback;
  final DateTime? createdAt;
  final DateTime? endedAt;
  final String? cancelledBy;
  final String? cancellationReason;

  const ConsultationSessionsModel({
    required this.id,
    this.patientId,
    this.pharmacistId,
    this.topic,
    this.status,
    this.rating,
    this.feedback,
    this.createdAt,
    this.endedAt,
    this.cancelledBy,
    this.cancellationReason,
  });

  factory ConsultationSessionsModel.fromJson(
    Map<String, dynamic> json,
  ) {
    return ConsultationSessionsModel(
      id: json['id'] as String,
      patientId: json['patient_id'] as String?,
      pharmacistId: json['pharmacist_id'] as String?,
      topic: json['topic'] as String?,
      status: json['status'] as String?,
      rating: json['rating'] as int?,
      feedback: json['feedback'] as String?,
      createdAt: json['created_at'] == null ? null : DateTime.parse(json['created_at'] as String),
      endedAt: json['ended_at'] == null ? null : DateTime.parse(json['ended_at'] as String),
      cancelledBy: json['cancelled_by'] as String?,
      cancellationReason: json['cancellation_reason'] as String?,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'patient_id': patientId,
      'pharmacist_id': pharmacistId,
      'topic': topic,
      'status': status,
      'rating': rating,
      'feedback': feedback,
      'created_at': createdAt?.toIso8601String(),
      'ended_at': endedAt?.toIso8601String(),
      'cancelled_by': cancelledBy,
      'cancellation_reason': cancellationReason,
    };
  }

  Map<String, dynamic> toInsertJson({
    bool includeId = false,
  }) {
    final json = <String, dynamic>{};
    if (includeId) {
      json['id'] = id;
    }
    if (patientId != null) {
      json['patient_id'] = patientId;
    }
    if (pharmacistId != null) {
      json['pharmacist_id'] = pharmacistId;
    }
    if (topic != null) {
      json['topic'] = topic;
    }
    if (status != null) {
      json['status'] = status;
    }
    if (rating != null) {
      json['rating'] = rating;
    }
    if (feedback != null) {
      json['feedback'] = feedback;
    }
    if (createdAt != null) {
      json['created_at'] = createdAt?.toIso8601String();
    }
    if (endedAt != null) {
      json['ended_at'] = endedAt?.toIso8601String();
    }
    if (cancelledBy != null) {
      json['cancelled_by'] = cancelledBy;
    }
    if (cancellationReason != null) {
      json['cancellation_reason'] = cancellationReason;
    }
    return json;
  }

  Map<String, dynamic> toUpdateJson({
    bool includeNulls = true,
  }) {
    final json = <String, dynamic>{};
    if (includeNulls || patientId != null) {
      json['patient_id'] = patientId;
    }
    if (includeNulls || pharmacistId != null) {
      json['pharmacist_id'] = pharmacistId;
    }
    if (includeNulls || topic != null) {
      json['topic'] = topic;
    }
    if (includeNulls || status != null) {
      json['status'] = status;
    }
    if (includeNulls || rating != null) {
      json['rating'] = rating;
    }
    if (includeNulls || feedback != null) {
      json['feedback'] = feedback;
    }
    if (includeNulls || createdAt != null) {
      json['created_at'] = createdAt?.toIso8601String();
    }
    if (includeNulls || endedAt != null) {
      json['ended_at'] = endedAt?.toIso8601String();
    }
    if (includeNulls || cancelledBy != null) {
      json['cancelled_by'] = cancelledBy;
    }
    if (includeNulls || cancellationReason != null) {
      json['cancellation_reason'] = cancellationReason;
    }
    return json;
  }

  ConsultationSessionsModel copyWith({
    Object? id = _unset,
    Object? patientId = _unset,
    Object? pharmacistId = _unset,
    Object? topic = _unset,
    Object? status = _unset,
    Object? rating = _unset,
    Object? feedback = _unset,
    Object? createdAt = _unset,
    Object? endedAt = _unset,
    Object? cancelledBy = _unset,
    Object? cancellationReason = _unset,
  }) {
    return ConsultationSessionsModel(
      id: id == _unset ? this.id : id as String,
      patientId: patientId == _unset ? this.patientId : patientId as String?,
      pharmacistId: pharmacistId == _unset ? this.pharmacistId : pharmacistId as String?,
      topic: topic == _unset ? this.topic : topic as String?,
      status: status == _unset ? this.status : status as String?,
      rating: rating == _unset ? this.rating : rating as int?,
      feedback: feedback == _unset ? this.feedback : feedback as String?,
      createdAt: createdAt == _unset ? this.createdAt : createdAt as DateTime?,
      endedAt: endedAt == _unset ? this.endedAt : endedAt as DateTime?,
      cancelledBy: cancelledBy == _unset ? this.cancelledBy : cancelledBy as String?,
      cancellationReason: cancellationReason == _unset ? this.cancellationReason : cancellationReason as String?,
    );
  }

  static const _unset = Object();
}
