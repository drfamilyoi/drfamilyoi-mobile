// GENERATED CODE - DO NOT MODIFY BY HAND.
// Source table: wallets

class WalletsModel {
  final String id;
  final String? pharmacistId;
  final num? balance;
  final num? totalEarned;
  final DateTime? updatedAt;
  final DateTime? createdAt;
  final int? version;

  const WalletsModel({
    required this.id,
    this.pharmacistId,
    this.balance,
    this.totalEarned,
    this.updatedAt,
    this.createdAt,
    this.version,
  });

  factory WalletsModel.fromJson(
    Map<String, dynamic> json,
  ) {
    return WalletsModel(
      id: json['id'] as String,
      pharmacistId: json['pharmacist_id'] as String?,
      balance: json['balance'] as num?,
      totalEarned: json['total_earned'] as num?,
      updatedAt: json['updated_at'] == null ? null : DateTime.parse(json['updated_at'] as String),
      createdAt: json['created_at'] == null ? null : DateTime.parse(json['created_at'] as String),
      version: json['version'] as int?,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'pharmacist_id': pharmacistId,
      'balance': balance,
      'total_earned': totalEarned,
      'updated_at': updatedAt?.toIso8601String(),
      'created_at': createdAt?.toIso8601String(),
      'version': version,
    };
  }

  Map<String, dynamic> toInsertJson({
    bool includeId = false,
  }) {
    final json = <String, dynamic>{};
    if (includeId) {
      json['id'] = id;
    }
    if (pharmacistId != null) {
      json['pharmacist_id'] = pharmacistId;
    }
    if (balance != null) {
      json['balance'] = balance;
    }
    if (totalEarned != null) {
      json['total_earned'] = totalEarned;
    }
    if (updatedAt != null) {
      json['updated_at'] = updatedAt?.toIso8601String();
    }
    if (createdAt != null) {
      json['created_at'] = createdAt?.toIso8601String();
    }
    if (version != null) {
      json['version'] = version;
    }
    return json;
  }

  Map<String, dynamic> toUpdateJson({
    bool includeNulls = true,
  }) {
    final json = <String, dynamic>{};
    if (includeNulls || pharmacistId != null) {
      json['pharmacist_id'] = pharmacistId;
    }
    if (includeNulls || balance != null) {
      json['balance'] = balance;
    }
    if (includeNulls || totalEarned != null) {
      json['total_earned'] = totalEarned;
    }
    if (includeNulls || updatedAt != null) {
      json['updated_at'] = updatedAt?.toIso8601String();
    }
    if (includeNulls || createdAt != null) {
      json['created_at'] = createdAt?.toIso8601String();
    }
    if (includeNulls || version != null) {
      json['version'] = version;
    }
    return json;
  }

  WalletsModel copyWith({
    Object? id = _unset,
    Object? pharmacistId = _unset,
    Object? balance = _unset,
    Object? totalEarned = _unset,
    Object? updatedAt = _unset,
    Object? createdAt = _unset,
    Object? version = _unset,
  }) {
    return WalletsModel(
      id: id == _unset ? this.id : id as String,
      pharmacistId: pharmacistId == _unset ? this.pharmacistId : pharmacistId as String?,
      balance: balance == _unset ? this.balance : balance as num?,
      totalEarned: totalEarned == _unset ? this.totalEarned : totalEarned as num?,
      updatedAt: updatedAt == _unset ? this.updatedAt : updatedAt as DateTime?,
      createdAt: createdAt == _unset ? this.createdAt : createdAt as DateTime?,
      version: version == _unset ? this.version : version as int?,
    );
  }

  static const _unset = Object();
}
