// GENERATED CODE - DO NOT MODIFY BY HAND.
// Source table: users

class UsersModel {
  final String id;
  final String email;
  final String fullName;
  final String? role;
  final String? fcmToken;
  final String? avatarUrl;
  final DateTime? createdAt;
  final DateTime? updatedAt;
  final String? phone;
  final String? address;
  final DateTime? deletedAt;
  final num? ratingAvg;
  final int? ratingCount;

  const UsersModel({
    required this.id,
    required this.email,
    required this.fullName,
    this.role,
    this.fcmToken,
    this.avatarUrl,
    this.createdAt,
    this.updatedAt,
    this.phone,
    this.address,
    this.deletedAt,
    this.ratingAvg,
    this.ratingCount,
  });

  factory UsersModel.fromJson(
    Map<String, dynamic> json,
  ) {
    return UsersModel(
      id: json['id'] as String,
      email: json['email'] as String,
      fullName: json['full_name'] as String,
      role: json['role'] as String?,
      fcmToken: json['fcm_token'] as String?,
      avatarUrl: json['avatar_url'] as String?,
      createdAt: json['created_at'] == null ? null : DateTime.parse(json['created_at'] as String),
      updatedAt: json['updated_at'] == null ? null : DateTime.parse(json['updated_at'] as String),
      phone: json['phone'] as String?,
      address: json['address'] as String?,
      deletedAt: json['deleted_at'] == null ? null : DateTime.parse(json['deleted_at'] as String),
      ratingAvg: json['rating_avg'] as num?,
      ratingCount: json['rating_count'] as int?,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'email': email,
      'full_name': fullName,
      'role': role,
      'fcm_token': fcmToken,
      'avatar_url': avatarUrl,
      'created_at': createdAt?.toIso8601String(),
      'updated_at': updatedAt?.toIso8601String(),
      'phone': phone,
      'address': address,
      'deleted_at': deletedAt?.toIso8601String(),
      'rating_avg': ratingAvg,
      'rating_count': ratingCount,
    };
  }

  Map<String, dynamic> toInsertJson({
    bool includeId = false,
  }) {
    final json = <String, dynamic>{};
    if (includeId) {
      json['id'] = id;
    }
    json['email'] = email;
    json['full_name'] = fullName;
    if (role != null) {
      json['role'] = role;
    }
    if (fcmToken != null) {
      json['fcm_token'] = fcmToken;
    }
    if (avatarUrl != null) {
      json['avatar_url'] = avatarUrl;
    }
    if (createdAt != null) {
      json['created_at'] = createdAt?.toIso8601String();
    }
    if (updatedAt != null) {
      json['updated_at'] = updatedAt?.toIso8601String();
    }
    if (phone != null) {
      json['phone'] = phone;
    }
    if (address != null) {
      json['address'] = address;
    }
    if (deletedAt != null) {
      json['deleted_at'] = deletedAt?.toIso8601String();
    }
    if (ratingAvg != null) {
      json['rating_avg'] = ratingAvg;
    }
    if (ratingCount != null) {
      json['rating_count'] = ratingCount;
    }
    return json;
  }

  Map<String, dynamic> toUpdateJson({
    bool includeNulls = true,
  }) {
    final json = <String, dynamic>{};
    json['email'] = email;
    json['full_name'] = fullName;
    if (includeNulls || role != null) {
      json['role'] = role;
    }
    if (includeNulls || fcmToken != null) {
      json['fcm_token'] = fcmToken;
    }
    if (includeNulls || avatarUrl != null) {
      json['avatar_url'] = avatarUrl;
    }
    if (includeNulls || createdAt != null) {
      json['created_at'] = createdAt?.toIso8601String();
    }
    if (includeNulls || updatedAt != null) {
      json['updated_at'] = updatedAt?.toIso8601String();
    }
    if (includeNulls || phone != null) {
      json['phone'] = phone;
    }
    if (includeNulls || address != null) {
      json['address'] = address;
    }
    if (includeNulls || deletedAt != null) {
      json['deleted_at'] = deletedAt?.toIso8601String();
    }
    if (includeNulls || ratingAvg != null) {
      json['rating_avg'] = ratingAvg;
    }
    if (includeNulls || ratingCount != null) {
      json['rating_count'] = ratingCount;
    }
    return json;
  }

  UsersModel copyWith({
    Object? id = _unset,
    Object? email = _unset,
    Object? fullName = _unset,
    Object? role = _unset,
    Object? fcmToken = _unset,
    Object? avatarUrl = _unset,
    Object? createdAt = _unset,
    Object? updatedAt = _unset,
    Object? phone = _unset,
    Object? address = _unset,
    Object? deletedAt = _unset,
    Object? ratingAvg = _unset,
    Object? ratingCount = _unset,
  }) {
    return UsersModel(
      id: id == _unset ? this.id : id as String,
      email: email == _unset ? this.email : email as String,
      fullName: fullName == _unset ? this.fullName : fullName as String,
      role: role == _unset ? this.role : role as String?,
      fcmToken: fcmToken == _unset ? this.fcmToken : fcmToken as String?,
      avatarUrl: avatarUrl == _unset ? this.avatarUrl : avatarUrl as String?,
      createdAt: createdAt == _unset ? this.createdAt : createdAt as DateTime?,
      updatedAt: updatedAt == _unset ? this.updatedAt : updatedAt as DateTime?,
      phone: phone == _unset ? this.phone : phone as String?,
      address: address == _unset ? this.address : address as String?,
      deletedAt: deletedAt == _unset ? this.deletedAt : deletedAt as DateTime?,
      ratingAvg: ratingAvg == _unset ? this.ratingAvg : ratingAvg as num?,
      ratingCount: ratingCount == _unset ? this.ratingCount : ratingCount as int?,
    );
  }

  static const _unset = Object();
}
