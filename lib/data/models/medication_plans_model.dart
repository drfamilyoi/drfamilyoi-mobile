// GENERATED CODE - DO NOT MODIFY BY HAND.
// Source table: medication_plans

class MedicationPlansModel {
  final String id;
  final String? patientId;
  final String? prescriptionId;
  final String? commercialDrugId;
  final String? customMedicineName;
  final String dosage;
  final String? instructions;
  final String? frequencyType;
  final int? stockQuantity;
  final DateTime startDate;
  final DateTime endDate;
  final String? status;
  final DateTime? createdAt;

  const MedicationPlansModel({
    required this.id,
    this.patientId,
    this.prescriptionId,
    this.commercialDrugId,
    this.customMedicineName,
    required this.dosage,
    this.instructions,
    this.frequencyType,
    this.stockQuantity,
    required this.startDate,
    required this.endDate,
    this.status,
    this.createdAt,
  });

  factory MedicationPlansModel.fromJson(
    Map<String, dynamic> json,
  ) {
    return MedicationPlansModel(
      id: json['id'] as String,
      patientId: json['patient_id'] as String?,
      prescriptionId: json['prescription_id'] as String?,
      commercialDrugId: json['commercial_drug_id'] as String?,
      customMedicineName: json['custom_medicine_name'] as String?,
      dosage: json['dosage'] as String,
      instructions: json['instructions'] as String?,
      frequencyType: json['frequency_type'] as String?,
      stockQuantity: json['stock_quantity'] as int?,
      startDate: DateTime.parse(json['start_date'] as String),
      endDate: DateTime.parse(json['end_date'] as String),
      status: json['status'] as String?,
      createdAt: json['created_at'] == null ? null : DateTime.parse(json['created_at'] as String),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'patient_id': patientId,
      'prescription_id': prescriptionId,
      'commercial_drug_id': commercialDrugId,
      'custom_medicine_name': customMedicineName,
      'dosage': dosage,
      'instructions': instructions,
      'frequency_type': frequencyType,
      'stock_quantity': stockQuantity,
      'start_date': startDate?.toIso8601String(),
      'end_date': endDate?.toIso8601String(),
      'status': status,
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
    if (prescriptionId != null) {
      json['prescription_id'] = prescriptionId;
    }
    if (commercialDrugId != null) {
      json['commercial_drug_id'] = commercialDrugId;
    }
    if (customMedicineName != null) {
      json['custom_medicine_name'] = customMedicineName;
    }
    json['dosage'] = dosage;
    if (instructions != null) {
      json['instructions'] = instructions;
    }
    if (frequencyType != null) {
      json['frequency_type'] = frequencyType;
    }
    if (stockQuantity != null) {
      json['stock_quantity'] = stockQuantity;
    }
    json['start_date'] = startDate?.toIso8601String();
    json['end_date'] = endDate?.toIso8601String();
    if (status != null) {
      json['status'] = status;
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
    if (includeNulls || prescriptionId != null) {
      json['prescription_id'] = prescriptionId;
    }
    if (includeNulls || commercialDrugId != null) {
      json['commercial_drug_id'] = commercialDrugId;
    }
    if (includeNulls || customMedicineName != null) {
      json['custom_medicine_name'] = customMedicineName;
    }
    json['dosage'] = dosage;
    if (includeNulls || instructions != null) {
      json['instructions'] = instructions;
    }
    if (includeNulls || frequencyType != null) {
      json['frequency_type'] = frequencyType;
    }
    if (includeNulls || stockQuantity != null) {
      json['stock_quantity'] = stockQuantity;
    }
    json['start_date'] = startDate?.toIso8601String();
    json['end_date'] = endDate?.toIso8601String();
    if (includeNulls || status != null) {
      json['status'] = status;
    }
    if (includeNulls || createdAt != null) {
      json['created_at'] = createdAt?.toIso8601String();
    }
    return json;
  }

  MedicationPlansModel copyWith({
    Object? id = _unset,
    Object? patientId = _unset,
    Object? prescriptionId = _unset,
    Object? commercialDrugId = _unset,
    Object? customMedicineName = _unset,
    Object? dosage = _unset,
    Object? instructions = _unset,
    Object? frequencyType = _unset,
    Object? stockQuantity = _unset,
    Object? startDate = _unset,
    Object? endDate = _unset,
    Object? status = _unset,
    Object? createdAt = _unset,
  }) {
    return MedicationPlansModel(
      id: id == _unset ? this.id : id as String,
      patientId: patientId == _unset ? this.patientId : patientId as String?,
      prescriptionId: prescriptionId == _unset ? this.prescriptionId : prescriptionId as String?,
      commercialDrugId: commercialDrugId == _unset ? this.commercialDrugId : commercialDrugId as String?,
      customMedicineName: customMedicineName == _unset ? this.customMedicineName : customMedicineName as String?,
      dosage: dosage == _unset ? this.dosage : dosage as String,
      instructions: instructions == _unset ? this.instructions : instructions as String?,
      frequencyType: frequencyType == _unset ? this.frequencyType : frequencyType as String?,
      stockQuantity: stockQuantity == _unset ? this.stockQuantity : stockQuantity as int?,
      startDate: startDate == _unset ? this.startDate : startDate as DateTime,
      endDate: endDate == _unset ? this.endDate : endDate as DateTime,
      status: status == _unset ? this.status : status as String?,
      createdAt: createdAt == _unset ? this.createdAt : createdAt as DateTime?,
    );
  }

  static const _unset = Object();
}
