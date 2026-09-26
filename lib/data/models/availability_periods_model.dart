// GENERATED CODE - DO NOT MODIFY BY HAND.
// Source table: availability_periods

class AvailabilityPeriodsModel {
  final String id;
  final String userId;
  final String startsAt;
  final String endsAt;
  final DateTime createdAt;

  const AvailabilityPeriodsModel({
    required this.id,
    required this.userId,
    required this.startsAt,
    required this.endsAt,
    required this.createdAt,
  });

  factory AvailabilityPeriodsModel.fromJson(
    Map<String, dynamic> json,
  ) {
    return AvailabilityPeriodsModel(
      id: json['id'] as String,
      userId: json['user_id'] as String,
      startsAt: json['starts_at'] as String,
      endsAt: json['ends_at'] as String,
      createdAt: DateTime.parse(json['created_at'] as String),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'user_id': userId,
      'starts_at': startsAt,
      'ends_at': endsAt,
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
    json['starts_at'] = startsAt;
    json['ends_at'] = endsAt;
    json['created_at'] = createdAt?.toIso8601String();
    return json;
  }

  Map<String, dynamic> toUpdateJson({
    bool includeNulls = true,
  }) {
    final json = <String, dynamic>{};
    json['user_id'] = userId;
    json['starts_at'] = startsAt;
    json['ends_at'] = endsAt;
    json['created_at'] = createdAt?.toIso8601String();
    return json;
  }

  AvailabilityPeriodsModel copyWith({
    Object? id = _unset,
    Object? userId = _unset,
    Object? startsAt = _unset,
    Object? endsAt = _unset,
    Object? createdAt = _unset,
  }) {
    return AvailabilityPeriodsModel(
      id: id == _unset ? this.id : id as String,
      userId: userId == _unset ? this.userId : userId as String,
      startsAt: startsAt == _unset ? this.startsAt : startsAt as String,
      endsAt: endsAt == _unset ? this.endsAt : endsAt as String,
      createdAt: createdAt == _unset ? this.createdAt : createdAt as DateTime,
    );
  }

  static const _unset = Object();
}
