// GENERATED CODE - DO NOT MODIFY BY HAND.
// Source table: pharmacist_credentials

class PharmacistCredentialsModel {
  final String id;
  final String userId;
  final String kind;
  final String title;
  final String? reference;
  final String? issuer;
  final DateTime? issuedOn;
  final DateTime? expiresOn;
  final String filePath;
  final bool verified;
  final DateTime createdAt;

  const PharmacistCredentialsModel({
    required this.id,
    required this.userId,
    required this.kind,
    required this.title,
    this.reference,
    this.issuer,
    this.issuedOn,
    this.expiresOn,
    required this.filePath,
    required this.verified,
    required this.createdAt,
  });

  factory PharmacistCredentialsModel.fromJson(
    Map<String, dynamic> json,
  ) {
    return PharmacistCredentialsModel(
      id: json['id'] as String,
      userId: json['user_id'] as String,
      kind: json['kind'] as String,
      title: json['title'] as String,
      reference: json['reference'] as String?,
      issuer: json['issuer'] as String?,
      issuedOn: json['issued_on'] == null ? null : DateTime.parse(json['issued_on'] as String),
      expiresOn: json['expires_on'] == null ? null : DateTime.parse(json['expires_on'] as String),
      filePath: json['file_path'] as String,
      verified: json['verified'] as bool,
      createdAt: DateTime.parse(json['created_at'] as String),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'user_id': userId,
      'kind': kind,
      'title': title,
      'reference': reference,
      'issuer': issuer,
      'issued_on': issuedOn?.toIso8601String(),
      'expires_on': expiresOn?.toIso8601String(),
      'file_path': filePath,
      'verified': verified,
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
    json['kind'] = kind;
    json['title'] = title;
    if (reference != null) {
      json['reference'] = reference;
    }
    if (issuer != null) {
      json['issuer'] = issuer;
    }
    if (issuedOn != null) {
      json['issued_on'] = issuedOn?.toIso8601String();
    }
    if (expiresOn != null) {
      json['expires_on'] = expiresOn?.toIso8601String();
    }
    json['file_path'] = filePath;
    json['verified'] = verified;
    json['created_at'] = createdAt?.toIso8601String();
    return json;
  }

  Map<String, dynamic> toUpdateJson({
    bool includeNulls = true,
  }) {
    final json = <String, dynamic>{};
    json['user_id'] = userId;
    json['kind'] = kind;
    json['title'] = title;
    if (includeNulls || reference != null) {
      json['reference'] = reference;
    }
    if (includeNulls || issuer != null) {
      json['issuer'] = issuer;
    }
    if (includeNulls || issuedOn != null) {
      json['issued_on'] = issuedOn?.toIso8601String();
    }
    if (includeNulls || expiresOn != null) {
      json['expires_on'] = expiresOn?.toIso8601String();
    }
    json['file_path'] = filePath;
    json['verified'] = verified;
    json['created_at'] = createdAt?.toIso8601String();
    return json;
  }

  PharmacistCredentialsModel copyWith({
    Object? id = _unset,
    Object? userId = _unset,
    Object? kind = _unset,
    Object? title = _unset,
    Object? reference = _unset,
    Object? issuer = _unset,
    Object? issuedOn = _unset,
    Object? expiresOn = _unset,
    Object? filePath = _unset,
    Object? verified = _unset,
    Object? createdAt = _unset,
  }) {
    return PharmacistCredentialsModel(
      id: id == _unset ? this.id : id as String,
      userId: userId == _unset ? this.userId : userId as String,
      kind: kind == _unset ? this.kind : kind as String,
      title: title == _unset ? this.title : title as String,
      reference: reference == _unset ? this.reference : reference as String?,
      issuer: issuer == _unset ? this.issuer : issuer as String?,
      issuedOn: issuedOn == _unset ? this.issuedOn : issuedOn as DateTime?,
      expiresOn: expiresOn == _unset ? this.expiresOn : expiresOn as DateTime?,
      filePath: filePath == _unset ? this.filePath : filePath as String,
      verified: verified == _unset ? this.verified : verified as bool,
      createdAt: createdAt == _unset ? this.createdAt : createdAt as DateTime,
    );
  }

  static const _unset = Object();
}
