// GENERATED CODE - DO NOT MODIFY BY HAND.
// Source table: daily_tips

class DailyTipsModel {
  final String id;
  final String title;
  final String content;
  final String? imageUrl;
  final bool? isActive;
  final DateTime? createdAt;

  const DailyTipsModel({
    required this.id,
    required this.title,
    required this.content,
    this.imageUrl,
    this.isActive,
    this.createdAt,
  });

  factory DailyTipsModel.fromJson(
    Map<String, dynamic> json,
  ) {
    return DailyTipsModel(
      id: json['id'] as String,
      title: json['title'] as String,
      content: json['content'] as String,
      imageUrl: json['image_url'] as String?,
      isActive: json['is_active'] as bool?,
      createdAt: json['created_at'] == null ? null : DateTime.parse(json['created_at'] as String),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'title': title,
      'content': content,
      'image_url': imageUrl,
      'is_active': isActive,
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
    json['title'] = title;
    json['content'] = content;
    if (imageUrl != null) {
      json['image_url'] = imageUrl;
    }
    if (isActive != null) {
      json['is_active'] = isActive;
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
    json['title'] = title;
    json['content'] = content;
    if (includeNulls || imageUrl != null) {
      json['image_url'] = imageUrl;
    }
    if (includeNulls || isActive != null) {
      json['is_active'] = isActive;
    }
    if (includeNulls || createdAt != null) {
      json['created_at'] = createdAt?.toIso8601String();
    }
    return json;
  }

  DailyTipsModel copyWith({
    Object? id = _unset,
    Object? title = _unset,
    Object? content = _unset,
    Object? imageUrl = _unset,
    Object? isActive = _unset,
    Object? createdAt = _unset,
  }) {
    return DailyTipsModel(
      id: id == _unset ? this.id : id as String,
      title: title == _unset ? this.title : title as String,
      content: content == _unset ? this.content : content as String,
      imageUrl: imageUrl == _unset ? this.imageUrl : imageUrl as String?,
      isActive: isActive == _unset ? this.isActive : isActive as bool?,
      createdAt: createdAt == _unset ? this.createdAt : createdAt as DateTime?,
    );
  }

  static const _unset = Object();
}
