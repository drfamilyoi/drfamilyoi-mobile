// GENERATED CODE - DO NOT MODIFY BY HAND.
// Source table: pharmacist_applications

class PharmacistApplicationsModel {
  final String id;
  final String userId;
  final String status;
  final String licenceNumber;
  final String? licenceIssuer;
  final int? licenceYear;
  final dynamic specialties;
  final String? workplace;
  final int? yearsExperience;
  final dynamic idDocumentPaths;
  final String portraitPath;
  final dynamic extraCertificatePaths;
  final String? termsVersion;
  final DateTime? termsAcceptedAt;
  final String accountNumber;
  final String accountHolderName;
  final String paymentQrPath;
  final String? rejectionReason;
  final String? reviewedBy;
  final DateTime? reviewedAt;
  final DateTime createdAt;
  final DateTime updatedAt;

  const PharmacistApplicationsModel({
    required this.id,
    required this.userId,
    required this.status,
    required this.licenceNumber,
    this.licenceIssuer,
    this.licenceYear,
    required this.specialties,
    this.workplace,
    this.yearsExperience,
    required this.idDocumentPaths,
    required this.portraitPath,
    required this.extraCertificatePaths,
    this.termsVersion,
    this.termsAcceptedAt,
    required this.accountNumber,
    required this.accountHolderName,
    required this.paymentQrPath,
    this.rejectionReason,
    this.reviewedBy,
    this.reviewedAt,
    required this.createdAt,
    required this.updatedAt,
  });

  factory PharmacistApplicationsModel.fromJson(
    Map<String, dynamic> json,
  ) {
    return PharmacistApplicationsModel(
      id: json['id'] as String,
      userId: json['user_id'] as String,
      status: json['status'] as String,
      licenceNumber: json['licence_number'] as String,
      licenceIssuer: json['licence_issuer'] as String?,
      licenceYear: json['licence_year'] as int?,
      specialties: json['specialties'],
      workplace: json['workplace'] as String?,
      yearsExperience: json['years_experience'] as int?,
      idDocumentPaths: json['id_document_paths'],
      portraitPath: json['portrait_path'] as String,
      extraCertificatePaths: json['extra_certificate_paths'],
      termsVersion: json['terms_version'] as String?,
      termsAcceptedAt: json['terms_accepted_at'] == null ? null : DateTime.parse(json['terms_accepted_at'] as String),
      accountNumber: json['account_number'] as String,
      accountHolderName: json['account_holder_name'] as String,
      paymentQrPath: json['payment_qr_path'] as String,
      rejectionReason: json['rejection_reason'] as String?,
      reviewedBy: json['reviewed_by'] as String?,
      reviewedAt: json['reviewed_at'] == null ? null : DateTime.parse(json['reviewed_at'] as String),
      createdAt: DateTime.parse(json['created_at'] as String),
      updatedAt: DateTime.parse(json['updated_at'] as String),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'user_id': userId,
      'status': status,
      'licence_number': licenceNumber,
      'licence_issuer': licenceIssuer,
      'licence_year': licenceYear,
      'specialties': specialties,
      'workplace': workplace,
      'years_experience': yearsExperience,
      'id_document_paths': idDocumentPaths,
      'portrait_path': portraitPath,
      'extra_certificate_paths': extraCertificatePaths,
      'terms_version': termsVersion,
      'terms_accepted_at': termsAcceptedAt?.toIso8601String(),
      'account_number': accountNumber,
      'account_holder_name': accountHolderName,
      'payment_qr_path': paymentQrPath,
      'rejection_reason': rejectionReason,
      'reviewed_by': reviewedBy,
      'reviewed_at': reviewedAt?.toIso8601String(),
      'created_at': createdAt?.toIso8601String(),
      'updated_at': updatedAt?.toIso8601String(),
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
    json['status'] = status;
    json['licence_number'] = licenceNumber;
    if (licenceIssuer != null) {
      json['licence_issuer'] = licenceIssuer;
    }
    if (licenceYear != null) {
      json['licence_year'] = licenceYear;
    }
    json['specialties'] = specialties;
    if (workplace != null) {
      json['workplace'] = workplace;
    }
    if (yearsExperience != null) {
      json['years_experience'] = yearsExperience;
    }
    json['id_document_paths'] = idDocumentPaths;
    json['portrait_path'] = portraitPath;
    json['extra_certificate_paths'] = extraCertificatePaths;
    if (termsVersion != null) {
      json['terms_version'] = termsVersion;
    }
    if (termsAcceptedAt != null) {
      json['terms_accepted_at'] = termsAcceptedAt?.toIso8601String();
    }
    json['account_number'] = accountNumber;
    json['account_holder_name'] = accountHolderName;
    json['payment_qr_path'] = paymentQrPath;
    if (rejectionReason != null) {
      json['rejection_reason'] = rejectionReason;
    }
    if (reviewedBy != null) {
      json['reviewed_by'] = reviewedBy;
    }
    if (reviewedAt != null) {
      json['reviewed_at'] = reviewedAt?.toIso8601String();
    }
    json['created_at'] = createdAt?.toIso8601String();
    json['updated_at'] = updatedAt?.toIso8601String();
    return json;
  }

  Map<String, dynamic> toUpdateJson({
    bool includeNulls = true,
  }) {
    final json = <String, dynamic>{};
    json['user_id'] = userId;
    json['status'] = status;
    json['licence_number'] = licenceNumber;
    if (includeNulls || licenceIssuer != null) {
      json['licence_issuer'] = licenceIssuer;
    }
    if (includeNulls || licenceYear != null) {
      json['licence_year'] = licenceYear;
    }
    json['specialties'] = specialties;
    if (includeNulls || workplace != null) {
      json['workplace'] = workplace;
    }
    if (includeNulls || yearsExperience != null) {
      json['years_experience'] = yearsExperience;
    }
    json['id_document_paths'] = idDocumentPaths;
    json['portrait_path'] = portraitPath;
    json['extra_certificate_paths'] = extraCertificatePaths;
    if (includeNulls || termsVersion != null) {
      json['terms_version'] = termsVersion;
    }
    if (includeNulls || termsAcceptedAt != null) {
      json['terms_accepted_at'] = termsAcceptedAt?.toIso8601String();
    }
    json['account_number'] = accountNumber;
    json['account_holder_name'] = accountHolderName;
    json['payment_qr_path'] = paymentQrPath;
    if (includeNulls || rejectionReason != null) {
      json['rejection_reason'] = rejectionReason;
    }
    if (includeNulls || reviewedBy != null) {
      json['reviewed_by'] = reviewedBy;
    }
    if (includeNulls || reviewedAt != null) {
      json['reviewed_at'] = reviewedAt?.toIso8601String();
    }
    json['created_at'] = createdAt?.toIso8601String();
    json['updated_at'] = updatedAt?.toIso8601String();
    return json;
  }

  PharmacistApplicationsModel copyWith({
    Object? id = _unset,
    Object? userId = _unset,
    Object? status = _unset,
    Object? licenceNumber = _unset,
    Object? licenceIssuer = _unset,
    Object? licenceYear = _unset,
    Object? specialties = _unset,
    Object? workplace = _unset,
    Object? yearsExperience = _unset,
    Object? idDocumentPaths = _unset,
    Object? portraitPath = _unset,
    Object? extraCertificatePaths = _unset,
    Object? termsVersion = _unset,
    Object? termsAcceptedAt = _unset,
    Object? accountNumber = _unset,
    Object? accountHolderName = _unset,
    Object? paymentQrPath = _unset,
    Object? rejectionReason = _unset,
    Object? reviewedBy = _unset,
    Object? reviewedAt = _unset,
    Object? createdAt = _unset,
    Object? updatedAt = _unset,
  }) {
    return PharmacistApplicationsModel(
      id: id == _unset ? this.id : id as String,
      userId: userId == _unset ? this.userId : userId as String,
      status: status == _unset ? this.status : status as String,
      licenceNumber: licenceNumber == _unset ? this.licenceNumber : licenceNumber as String,
      licenceIssuer: licenceIssuer == _unset ? this.licenceIssuer : licenceIssuer as String?,
      licenceYear: licenceYear == _unset ? this.licenceYear : licenceYear as int?,
      specialties: specialties == _unset ? this.specialties : specialties as dynamic,
      workplace: workplace == _unset ? this.workplace : workplace as String?,
      yearsExperience: yearsExperience == _unset ? this.yearsExperience : yearsExperience as int?,
      idDocumentPaths: idDocumentPaths == _unset ? this.idDocumentPaths : idDocumentPaths as dynamic,
      portraitPath: portraitPath == _unset ? this.portraitPath : portraitPath as String,
      extraCertificatePaths: extraCertificatePaths == _unset ? this.extraCertificatePaths : extraCertificatePaths as dynamic,
      termsVersion: termsVersion == _unset ? this.termsVersion : termsVersion as String?,
      termsAcceptedAt: termsAcceptedAt == _unset ? this.termsAcceptedAt : termsAcceptedAt as DateTime?,
      accountNumber: accountNumber == _unset ? this.accountNumber : accountNumber as String,
      accountHolderName: accountHolderName == _unset ? this.accountHolderName : accountHolderName as String,
      paymentQrPath: paymentQrPath == _unset ? this.paymentQrPath : paymentQrPath as String,
      rejectionReason: rejectionReason == _unset ? this.rejectionReason : rejectionReason as String?,
      reviewedBy: reviewedBy == _unset ? this.reviewedBy : reviewedBy as String?,
      reviewedAt: reviewedAt == _unset ? this.reviewedAt : reviewedAt as DateTime?,
      createdAt: createdAt == _unset ? this.createdAt : createdAt as DateTime,
      updatedAt: updatedAt == _unset ? this.updatedAt : updatedAt as DateTime,
    );
  }

  static const _unset = Object();
}
