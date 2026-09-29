// GENERATED CODE - DO NOT MODIFY BY HAND.
// Source table: pharmacist_applications

class PharmacistApplicationsModel {
  final String id;
  final String userId;
  final String? specialty;
  final int? yearsExperience;
  final String licensePath;
  final String? diplomaPath;
  final String bankName;
  final String bankAccountNumber;
  final String bankAccountName;
  final String? payoutQrPath;
  final String status;
  final String? adminNotes;
  final String? reviewedBy;
  final DateTime? reviewedAt;
  final DateTime? createdAt;

  const PharmacistApplicationsModel({
    required this.id,
    required this.userId,
    this.specialty,
    this.yearsExperience,
    required this.licensePath,
    this.diplomaPath,
    required this.bankName,
    required this.bankAccountNumber,
    required this.bankAccountName,
    this.payoutQrPath,
    required this.status,
    this.adminNotes,
    this.reviewedBy,
    this.reviewedAt,
    this.createdAt,
  });

  factory PharmacistApplicationsModel.fromJson(
    Map<String, dynamic> json,
  ) {
    return PharmacistApplicationsModel(
      id: json['id'] as String,
      userId: json['user_id'] as String,
      specialty: json['specialty'] as String?,
      yearsExperience: json['years_experience'] as int?,
      licensePath: json['license_path'] as String,
      diplomaPath: json['diploma_path'] as String?,
      bankName: json['bank_name'] as String,
      bankAccountNumber: json['bank_account_number'] as String,
      bankAccountName: json['bank_account_name'] as String,
      payoutQrPath: json['payout_qr_path'] as String?,
      status: json['status'] as String,
      adminNotes: json['admin_notes'] as String?,
      reviewedBy: json['reviewed_by'] as String?,
      reviewedAt: json['reviewed_at'] == null ? null : DateTime.parse(json['reviewed_at'] as String),
      createdAt: json['created_at'] == null ? null : DateTime.parse(json['created_at'] as String),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'user_id': userId,
      'specialty': specialty,
      'years_experience': yearsExperience,
      'license_path': licensePath,
      'diploma_path': diplomaPath,
      'bank_name': bankName,
      'bank_account_number': bankAccountNumber,
      'bank_account_name': bankAccountName,
      'payout_qr_path': payoutQrPath,
      'status': status,
      'admin_notes': adminNotes,
      'reviewed_by': reviewedBy,
      'reviewed_at': reviewedAt?.toIso8601String(),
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
    json['user_id'] = userId;
    if (specialty != null) {
      json['specialty'] = specialty;
    }
    if (yearsExperience != null) {
      json['years_experience'] = yearsExperience;
    }
    json['license_path'] = licensePath;
    if (diplomaPath != null) {
      json['diploma_path'] = diplomaPath;
    }
    json['bank_name'] = bankName;
    json['bank_account_number'] = bankAccountNumber;
    json['bank_account_name'] = bankAccountName;
    if (payoutQrPath != null) {
      json['payout_qr_path'] = payoutQrPath;
    }
    json['status'] = status;
    if (adminNotes != null) {
      json['admin_notes'] = adminNotes;
    }
    if (reviewedBy != null) {
      json['reviewed_by'] = reviewedBy;
    }
    if (reviewedAt != null) {
      json['reviewed_at'] = reviewedAt?.toIso8601String();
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
    json['user_id'] = userId;
    if (includeNulls || specialty != null) {
      json['specialty'] = specialty;
    }
    if (includeNulls || yearsExperience != null) {
      json['years_experience'] = yearsExperience;
    }
    json['license_path'] = licensePath;
    if (includeNulls || diplomaPath != null) {
      json['diploma_path'] = diplomaPath;
    }
    json['bank_name'] = bankName;
    json['bank_account_number'] = bankAccountNumber;
    json['bank_account_name'] = bankAccountName;
    if (includeNulls || payoutQrPath != null) {
      json['payout_qr_path'] = payoutQrPath;
    }
    json['status'] = status;
    if (includeNulls || adminNotes != null) {
      json['admin_notes'] = adminNotes;
    }
    if (includeNulls || reviewedBy != null) {
      json['reviewed_by'] = reviewedBy;
    }
    if (includeNulls || reviewedAt != null) {
      json['reviewed_at'] = reviewedAt?.toIso8601String();
    }
    if (includeNulls || createdAt != null) {
      json['created_at'] = createdAt?.toIso8601String();
    }
    return json;
  }

  PharmacistApplicationsModel copyWith({
    Object? id = _unset,
    Object? userId = _unset,
    Object? specialty = _unset,
    Object? yearsExperience = _unset,
    Object? licensePath = _unset,
    Object? diplomaPath = _unset,
    Object? bankName = _unset,
    Object? bankAccountNumber = _unset,
    Object? bankAccountName = _unset,
    Object? payoutQrPath = _unset,
    Object? status = _unset,
    Object? adminNotes = _unset,
    Object? reviewedBy = _unset,
    Object? reviewedAt = _unset,
    Object? createdAt = _unset,
  }) {
    return PharmacistApplicationsModel(
      id: id == _unset ? this.id : id as String,
      userId: userId == _unset ? this.userId : userId as String,
      specialty: specialty == _unset ? this.specialty : specialty as String?,
      yearsExperience: yearsExperience == _unset ? this.yearsExperience : yearsExperience as int?,
      licensePath: licensePath == _unset ? this.licensePath : licensePath as String,
      diplomaPath: diplomaPath == _unset ? this.diplomaPath : diplomaPath as String?,
      bankName: bankName == _unset ? this.bankName : bankName as String,
      bankAccountNumber: bankAccountNumber == _unset ? this.bankAccountNumber : bankAccountNumber as String,
      bankAccountName: bankAccountName == _unset ? this.bankAccountName : bankAccountName as String,
      payoutQrPath: payoutQrPath == _unset ? this.payoutQrPath : payoutQrPath as String?,
      status: status == _unset ? this.status : status as String,
      adminNotes: adminNotes == _unset ? this.adminNotes : adminNotes as String?,
      reviewedBy: reviewedBy == _unset ? this.reviewedBy : reviewedBy as String?,
      reviewedAt: reviewedAt == _unset ? this.reviewedAt : reviewedAt as DateTime?,
      createdAt: createdAt == _unset ? this.createdAt : createdAt as DateTime?,
    );
  }

  static const _unset = Object();
}
