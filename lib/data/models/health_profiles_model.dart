// GENERATED CODE - DO NOT MODIFY BY HAND.
// Source table: health_profiles

class HealthProfilesModel {
  final String id;
  final String? userId;
  final DateTime? dateOfBirth;
  final String? gender;
  final String? bloodType;
  final num? weightKg;
  final num? heightCm;
  final Map<String, dynamic>? medicalData;
  final DateTime? createdAt;

  const HealthProfilesModel({
    required this.id,
    this.userId,
    this.dateOfBirth,
    this.gender,
    this.bloodType,
    this.weightKg,
    this.heightCm,
    this.medicalData,
    this.createdAt,
  });

  factory HealthProfilesModel.fromJson(
    Map<String, dynamic> json,
  ) {
    return HealthProfilesModel(
      id: json['id'] as String,
      userId: json['user_id'] as String?,
      dateOfBirth: json['date_of_birth'] == null ? null : DateTime.parse(json['date_of_birth'] as String),
      gender: json['gender'] as String?,
      bloodType: json['blood_type'] as String?,
      weightKg: json['weight_kg'] as num?,
      heightCm: json['height_cm'] as num?,
      medicalData: json['medical_data'] == null ? null : Map<String, dynamic>.from(json['medical_data'] as Map),
      createdAt: json['created_at'] == null ? null : DateTime.parse(json['created_at'] as String),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'user_id': userId,
      'date_of_birth': dateOfBirth?.toIso8601String(),
      'gender': gender,
      'blood_type': bloodType,
      'weight_kg': weightKg,
      'height_cm': heightCm,
      'medical_data': medicalData,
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
    if (userId != null) {
      json['user_id'] = userId;
    }
    if (dateOfBirth != null) {
      json['date_of_birth'] = dateOfBirth?.toIso8601String();
    }
    if (gender != null) {
      json['gender'] = gender;
    }
    if (bloodType != null) {
      json['blood_type'] = bloodType;
    }
    if (weightKg != null) {
      json['weight_kg'] = weightKg;
    }
    if (heightCm != null) {
      json['height_cm'] = heightCm;
    }
    if (medicalData != null) {
      json['medical_data'] = medicalData;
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
    if (includeNulls || userId != null) {
      json['user_id'] = userId;
    }
    if (includeNulls || dateOfBirth != null) {
      json['date_of_birth'] = dateOfBirth?.toIso8601String();
    }
    if (includeNulls || gender != null) {
      json['gender'] = gender;
    }
    if (includeNulls || bloodType != null) {
      json['blood_type'] = bloodType;
    }
    if (includeNulls || weightKg != null) {
      json['weight_kg'] = weightKg;
    }
    if (includeNulls || heightCm != null) {
      json['height_cm'] = heightCm;
    }
    if (includeNulls || medicalData != null) {
      json['medical_data'] = medicalData;
    }
    if (includeNulls || createdAt != null) {
      json['created_at'] = createdAt?.toIso8601String();
    }
    return json;
  }

  HealthProfilesModel copyWith({
    Object? id = _unset,
    Object? userId = _unset,
    Object? dateOfBirth = _unset,
    Object? gender = _unset,
    Object? bloodType = _unset,
    Object? weightKg = _unset,
    Object? heightCm = _unset,
    Object? medicalData = _unset,
    Object? createdAt = _unset,
  }) {
    return HealthProfilesModel(
      id: id == _unset ? this.id : id as String,
      userId: userId == _unset ? this.userId : userId as String?,
      dateOfBirth: dateOfBirth == _unset ? this.dateOfBirth : dateOfBirth as DateTime?,
      gender: gender == _unset ? this.gender : gender as String?,
      bloodType: bloodType == _unset ? this.bloodType : bloodType as String?,
      weightKg: weightKg == _unset ? this.weightKg : weightKg as num?,
      heightCm: heightCm == _unset ? this.heightCm : heightCm as num?,
      medicalData: medicalData == _unset ? this.medicalData : medicalData as Map<String, dynamic>?,
      createdAt: createdAt == _unset ? this.createdAt : createdAt as DateTime?,
    );
  }

  static const _unset = Object();
}
