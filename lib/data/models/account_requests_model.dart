// GENERATED CODE - DO NOT MODIFY BY HAND.
// Source table: account_requests

class AccountRequestsModel {
  final String id;
  final String userId;
  final String kind;
  final String status;
  final DateTime createdAt;

  const AccountRequestsModel({
    required this.id,
    required this.userId,
    required this.kind,
    required this.status,
    required this.createdAt,
  });

  factory AccountRequestsModel.fromJson(
    Map<String, dynamic> json,
  ) {
    return AccountRequestsModel(
      id: json['id'] as String,
      userId: json['user_id'] as String,
      kind: json['kind'] as String,
      status: json['status'] as String,
      createdAt: DateTime.parse(json['created_at'] as String),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'user_id': userId,
      'kind': kind,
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
    json['user_id'] = userId;
    json['kind'] = kind;
    json['status'] = status;
    json['created_at'] = createdAt?.toIso8601String();
    return json;
  }

  Map<String, dynamic> toUpdateJson({
    bool includeNulls = true,
  }) {
    final json = <String, dynamic>{};
    json['user_id'] = userId;
    json['kind'] = kind;
    json['status'] = status;
    json['created_at'] = createdAt?.toIso8601String();
    return json;
  }

  AccountRequestsModel copyWith({
    Object? id = _unset,
    Object? userId = _unset,
    Object? kind = _unset,
    Object? status = _unset,
    Object? createdAt = _unset,
  }) {
    return AccountRequestsModel(
      id: id == _unset ? this.id : id as String,
      userId: userId == _unset ? this.userId : userId as String,
      kind: kind == _unset ? this.kind : kind as String,
      status: status == _unset ? this.status : status as String,
      createdAt: createdAt == _unset ? this.createdAt : createdAt as DateTime,
    );
  }

  static const _unset = Object();
}
