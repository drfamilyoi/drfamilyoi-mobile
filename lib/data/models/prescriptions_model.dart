// GENERATED CODE - DO NOT MODIFY BY HAND.
// Source table: prescriptions

class PrescriptionsModel {
  final String id;
  final String? patientId;
  final String? createdBy;
  final String? imageUrl;
  final String? diagnose;
  final String? ocrStatus;
  final String? ocrRawText;
  final DateTime? createdAt;

  const PrescriptionsModel({
    required this.id,
    this.patientId,
    this.createdBy,
    this.imageUrl,
    this.diagnose,
    this.ocrStatus,
    this.ocrRawText,
    this.createdAt,
  });

  factory PrescriptionsModel.fromJson(
    Map<String, dynamic> json,
  ) {
    return PrescriptionsModel(
      id: json['id'] as String,
      patientId: json['patient_id'] as String?,
      createdBy: json['created_by'] as String?,
      imageUrl: json['image_url'] as String?,
      diagnose: json['diagnose'] as String?,
      ocrStatus: json['ocr_status'] as String?,
      ocrRawText: json['ocr_raw_text'] as String?,
      createdAt: json['created_at'] == null ? null : DateTime.parse(json['created_at'] as String),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'patient_id': patientId,
      'created_by': createdBy,
      'image_url': imageUrl,
      'diagnose': diagnose,
      'ocr_status': ocrStatus,
      'ocr_raw_text': ocrRawText,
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
    if (patientId != null) {
      json['patient_id'] = patientId;
    }
    if (createdBy != null) {
      json['created_by'] = createdBy;
    }
    if (imageUrl != null) {
      json['image_url'] = imageUrl;
    }
    if (diagnose != null) {
      json['diagnose'] = diagnose;
    }
    if (ocrStatus != null) {
      json['ocr_status'] = ocrStatus;
    }
    if (ocrRawText != null) {
      json['ocr_raw_text'] = ocrRawText;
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
    if (includeNulls || patientId != null) {
      json['patient_id'] = patientId;
    }
    if (includeNulls || createdBy != null) {
      json['created_by'] = createdBy;
    }
    if (includeNulls || imageUrl != null) {
      json['image_url'] = imageUrl;
    }
    if (includeNulls || diagnose != null) {
      json['diagnose'] = diagnose;
    }
    if (includeNulls || ocrStatus != null) {
      json['ocr_status'] = ocrStatus;
    }
    if (includeNulls || ocrRawText != null) {
      json['ocr_raw_text'] = ocrRawText;
    }
    if (includeNulls || createdAt != null) {
      json['created_at'] = createdAt?.toIso8601String();
    }
    return json;
  }

  PrescriptionsModel copyWith({
    Object? id = _unset,
    Object? patientId = _unset,
    Object? createdBy = _unset,
    Object? imageUrl = _unset,
    Object? diagnose = _unset,
    Object? ocrStatus = _unset,
    Object? ocrRawText = _unset,
    Object? createdAt = _unset,
  }) {
    return PrescriptionsModel(
      id: id == _unset ? this.id : id as String,
      patientId: patientId == _unset ? this.patientId : patientId as String?,
      createdBy: createdBy == _unset ? this.createdBy : createdBy as String?,
      imageUrl: imageUrl == _unset ? this.imageUrl : imageUrl as String?,
      diagnose: diagnose == _unset ? this.diagnose : diagnose as String?,
      ocrStatus: ocrStatus == _unset ? this.ocrStatus : ocrStatus as String?,
      ocrRawText: ocrRawText == _unset ? this.ocrRawText : ocrRawText as String?,
      createdAt: createdAt == _unset ? this.createdAt : createdAt as DateTime?,
    );
  }

  static const _unset = Object();
}
