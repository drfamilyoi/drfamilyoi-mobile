// GENERATED CODE - DO NOT MODIFY BY HAND.
// Source table: pharmacist_profiles

class PharmacistProfilesModel {
  final String userId;
  final String? applicationId;
  final String licenceNumber;
  final String? licenceIssuer;
  final DateTime? licenceExpiresOn;
  final String? workplace;
  final int? yearsExperience;
  final String? bio;
  final dynamic specialties;
  final dynamic languages;
  final String? suspensionReason;
  final int bookingSlotMinutes;
  final DateTime createdAt;
  final DateTime updatedAt;

  const PharmacistProfilesModel({
    required this.userId,
    this.applicationId,
    required this.licenceNumber,
    this.licenceIssuer,
    this.licenceExpiresOn,
    this.workplace,
    this.yearsExperience,
    this.bio,
    required this.specialties,
    required this.languages,
    this.suspensionReason,
    required this.bookingSlotMinutes,
    required this.createdAt,
    required this.updatedAt,
  });

  factory PharmacistProfilesModel.fromJson(
    Map<String, dynamic> json,
  ) {
    return PharmacistProfilesModel(
      userId: json['user_id'] as String,
      applicationId: json['application_id'] as String?,
      licenceNumber: json['licence_number'] as String,
      licenceIssuer: json['licence_issuer'] as String?,
      licenceExpiresOn: json['licence_expires_on'] == null ? null : DateTime.parse(json['licence_expires_on'] as String),
      workplace: json['workplace'] as String?,
      yearsExperience: json['years_experience'] as int?,
      bio: json['bio'] as String?,
      specialties: json['specialties'],
      languages: json['languages'],
      suspensionReason: json['suspension_reason'] as String?,
      bookingSlotMinutes: json['booking_slot_minutes'] as int,
      createdAt: DateTime.parse(json['created_at'] as String),
      updatedAt: DateTime.parse(json['updated_at'] as String),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'user_id': userId,
      'application_id': applicationId,
      'licence_number': licenceNumber,
      'licence_issuer': licenceIssuer,
      'licence_expires_on': licenceExpiresOn?.toIso8601String(),
      'workplace': workplace,
      'years_experience': yearsExperience,
      'bio': bio,
      'specialties': specialties,
      'languages': languages,
      'suspension_reason': suspensionReason,
      'booking_slot_minutes': bookingSlotMinutes,
      'created_at': createdAt?.toIso8601String(),
      'updated_at': updatedAt?.toIso8601String(),
    };
  }

  Map<String, dynamic> toInsertJson({
    bool includeId = false,
  }) {
    final json = <String, dynamic>{};
    if (includeId) {
      json['user_id'] = userId;
    }
    if (applicationId != null) {
      json['application_id'] = applicationId;
    }
    json['licence_number'] = licenceNumber;
    if (licenceIssuer != null) {
      json['licence_issuer'] = licenceIssuer;
    }
    if (licenceExpiresOn != null) {
      json['licence_expires_on'] = licenceExpiresOn?.toIso8601String();
    }
    if (workplace != null) {
      json['workplace'] = workplace;
    }
    if (yearsExperience != null) {
      json['years_experience'] = yearsExperience;
    }
    if (bio != null) {
      json['bio'] = bio;
    }
    json['specialties'] = specialties;
    json['languages'] = languages;
    if (suspensionReason != null) {
      json['suspension_reason'] = suspensionReason;
    }
    json['booking_slot_minutes'] = bookingSlotMinutes;
    json['created_at'] = createdAt?.toIso8601String();
    json['updated_at'] = updatedAt?.toIso8601String();
    return json;
  }

  Map<String, dynamic> toUpdateJson({
    bool includeNulls = true,
  }) {
    final json = <String, dynamic>{};
    if (includeNulls || applicationId != null) {
      json['application_id'] = applicationId;
    }
    json['licence_number'] = licenceNumber;
    if (includeNulls || licenceIssuer != null) {
      json['licence_issuer'] = licenceIssuer;
    }
    if (includeNulls || licenceExpiresOn != null) {
      json['licence_expires_on'] = licenceExpiresOn?.toIso8601String();
    }
    if (includeNulls || workplace != null) {
      json['workplace'] = workplace;
    }
    if (includeNulls || yearsExperience != null) {
      json['years_experience'] = yearsExperience;
    }
    if (includeNulls || bio != null) {
      json['bio'] = bio;
    }
    json['specialties'] = specialties;
    json['languages'] = languages;
    if (includeNulls || suspensionReason != null) {
      json['suspension_reason'] = suspensionReason;
    }
    json['booking_slot_minutes'] = bookingSlotMinutes;
    json['created_at'] = createdAt?.toIso8601String();
    json['updated_at'] = updatedAt?.toIso8601String();
    return json;
  }

  PharmacistProfilesModel copyWith({
    Object? userId = _unset,
    Object? applicationId = _unset,
    Object? licenceNumber = _unset,
    Object? licenceIssuer = _unset,
    Object? licenceExpiresOn = _unset,
    Object? workplace = _unset,
    Object? yearsExperience = _unset,
    Object? bio = _unset,
    Object? specialties = _unset,
    Object? languages = _unset,
    Object? suspensionReason = _unset,
    Object? bookingSlotMinutes = _unset,
    Object? createdAt = _unset,
    Object? updatedAt = _unset,
  }) {
    return PharmacistProfilesModel(
      userId: userId == _unset ? this.userId : userId as String,
      applicationId: applicationId == _unset ? this.applicationId : applicationId as String?,
      licenceNumber: licenceNumber == _unset ? this.licenceNumber : licenceNumber as String,
      licenceIssuer: licenceIssuer == _unset ? this.licenceIssuer : licenceIssuer as String?,
      licenceExpiresOn: licenceExpiresOn == _unset ? this.licenceExpiresOn : licenceExpiresOn as DateTime?,
      workplace: workplace == _unset ? this.workplace : workplace as String?,
      yearsExperience: yearsExperience == _unset ? this.yearsExperience : yearsExperience as int?,
      bio: bio == _unset ? this.bio : bio as String?,
      specialties: specialties == _unset ? this.specialties : specialties as dynamic,
      languages: languages == _unset ? this.languages : languages as dynamic,
      suspensionReason: suspensionReason == _unset ? this.suspensionReason : suspensionReason as String?,
      bookingSlotMinutes: bookingSlotMinutes == _unset ? this.bookingSlotMinutes : bookingSlotMinutes as int,
      createdAt: createdAt == _unset ? this.createdAt : createdAt as DateTime,
      updatedAt: updatedAt == _unset ? this.updatedAt : updatedAt as DateTime,
    );
  }

  static const _unset = Object();
}
