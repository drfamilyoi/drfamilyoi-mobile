// GENERATED CODE - DO NOT MODIFY BY HAND.
// Source table: chat_messages

class ChatMessagesModel {
  final String id;
  final String? sessionId;
  final String? senderId;
  final String? messageType;
  final String content;
  final bool? isRead;
  final DateTime? createdAt;

  const ChatMessagesModel({
    required this.id,
    this.sessionId,
    this.senderId,
    this.messageType,
    required this.content,
    this.isRead,
    this.createdAt,
  });

  factory ChatMessagesModel.fromJson(
    Map<String, dynamic> json,
  ) {
    return ChatMessagesModel(
      id: json['id'] as String,
      sessionId: json['session_id'] as String?,
      senderId: json['sender_id'] as String?,
      messageType: json['message_type'] as String?,
      content: json['content'] as String,
      isRead: json['is_read'] as bool?,
      createdAt: json['created_at'] == null ? null : DateTime.parse(json['created_at'] as String),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'session_id': sessionId,
      'sender_id': senderId,
      'message_type': messageType,
      'content': content,
      'is_read': isRead,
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
    if (sessionId != null) {
      json['session_id'] = sessionId;
    }
    if (senderId != null) {
      json['sender_id'] = senderId;
    }
    if (messageType != null) {
      json['message_type'] = messageType;
    }
    json['content'] = content;
    if (isRead != null) {
      json['is_read'] = isRead;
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
    if (includeNulls || sessionId != null) {
      json['session_id'] = sessionId;
    }
    if (includeNulls || senderId != null) {
      json['sender_id'] = senderId;
    }
    if (includeNulls || messageType != null) {
      json['message_type'] = messageType;
    }
    json['content'] = content;
    if (includeNulls || isRead != null) {
      json['is_read'] = isRead;
    }
    if (includeNulls || createdAt != null) {
      json['created_at'] = createdAt?.toIso8601String();
    }
    return json;
  }

  ChatMessagesModel copyWith({
    Object? id = _unset,
    Object? sessionId = _unset,
    Object? senderId = _unset,
    Object? messageType = _unset,
    Object? content = _unset,
    Object? isRead = _unset,
    Object? createdAt = _unset,
  }) {
    return ChatMessagesModel(
      id: id == _unset ? this.id : id as String,
      sessionId: sessionId == _unset ? this.sessionId : sessionId as String?,
      senderId: senderId == _unset ? this.senderId : senderId as String?,
      messageType: messageType == _unset ? this.messageType : messageType as String?,
      content: content == _unset ? this.content : content as String,
      isRead: isRead == _unset ? this.isRead : isRead as bool?,
      createdAt: createdAt == _unset ? this.createdAt : createdAt as DateTime?,
    );
  }

  static const _unset = Object();
}
