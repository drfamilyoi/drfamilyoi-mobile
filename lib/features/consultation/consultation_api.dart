// Phòng tư vấn sau khi dược sĩ nhận ca (migration 065, BE ConsultationWorkspaceController):
// chat chữ, kết thúc + đánh giá, ghi chú riêng của dược sĩ, trang đánh giá, khiếu nại.
// consultation_sessions và chat_messages đã khoá với client (063), nên mọi thứ đi qua BE —
// không đọc Supabase trực tiếp ở đây.
import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:http/http.dart' as http;

import '../../pharmacist/data/backend.dart';
import '../ai/ai_chat_api.dart' show aiBackendUrl;

/// sessionId của mỗi push CONSULT_MESSAGE / CONSULT_ENDED khi app đang mở: màn chat của phiên đó
/// tải lại ngay thay vì chờ lượt 5 giây (push_notification_service.dart đổ vào đây).
final consultPushes = StreamController<String>.broadcast();

DateTime? _time(Object? v) => v is String ? DateTime.parse(v).toLocal() : null;

class ConsultSession {
  final String id;
  final String status; // PENDING | ACTIVE | REJECTED | CANCELLED | EXPIRED | COMPLETED
  final String topic;
  final String? requestNote;
  final String patientId;
  final String pharmacistId;
  final String patientName;
  final String pharmacistName;
  final DateTime? acceptedAt;
  final DateTime? endedAt;
  final String? endedBy;
  final int? rating;

  const ConsultSession({
    required this.id,
    required this.status,
    required this.topic,
    this.requestNote,
    required this.patientId,
    required this.pharmacistId,
    required this.patientName,
    required this.pharmacistName,
    this.acceptedAt,
    this.endedAt,
    this.endedBy,
    this.rating,
  });

  bool get active => status == 'ACTIVE';

  factory ConsultSession.fromJson(Map<String, dynamic> j) => ConsultSession(
        id: '${j['id']}',
        status: '${j['status']}',
        topic: '${j['topic'] ?? ''}',
        requestNote: j['requestNote'] as String?,
        patientId: '${j['patientId'] ?? ''}',
        pharmacistId: '${j['pharmacistId'] ?? ''}',
        patientName: '${j['patientName'] ?? ''}',
        pharmacistName: '${j['pharmacistName'] ?? ''}',
        acceptedAt: _time(j['acceptedAt']),
        endedAt: _time(j['endedAt']),
        endedBy: j['endedBy'] as String?,
        rating: (j['rating'] as num?)?.toInt(),
      );
}

enum SendState { sent, sending, failed }

class ChatMessage {
  final String id;
  final String senderId;
  final String content;
  final DateTime createdAt;
  final SendState state;

  const ChatMessage(this.id, this.senderId, this.content, this.createdAt, [this.state = SendState.sent]);

  factory ChatMessage.fromJson(Map<String, dynamic> j) =>
      ChatMessage('${j['id']}', '${j['senderId']}', '${j['content']}', DateTime.parse('${j['createdAt']}').toLocal());

  ChatMessage withState(SendState s) => ChatMessage(id, senderId, content, createdAt, s);
}

class ConsultThread {
  final ConsultSession session;
  final String role; // PATIENT | PHARMACIST — vai của người đang xem
  final List<ChatMessage> messages;
  const ConsultThread(this.session, this.role, this.messages);
}

class ConsultNote {
  final String content;
  final DateTime? updatedAt;
  final bool editable; // chỉ khi phiên còn ACTIVE (DFOI-30)
  const ConsultNote(this.content, this.updatedAt, this.editable);

  factory ConsultNote.fromJson(Map<String, dynamic> j) =>
      ConsultNote('${j['content'] ?? ''}', _time(j['updatedAt']), j['editable'] == true);
}

class Review {
  final String sessionId;
  final int rating;
  final String? feedback;
  final String topic;
  final DateTime ratedAt;
  final String patientFirstName;
  const Review(this.sessionId, this.rating, this.feedback, this.topic, this.ratedAt, this.patientFirstName);

  factory Review.fromJson(Map<String, dynamic> j) => Review('${j['sessionId']}', (j['rating'] as num).toInt(),
      j['feedback'] as String?, '${j['topic'] ?? ''}', DateTime.parse('${j['ratedAt']}').toLocal(),
      '${j['patientFirstName'] ?? 'Bệnh nhân'}');
}

class ReviewPage {
  final double ratingAvg;
  final int ratingCount;
  final Map<int, int> histogram; // sao → số lượt
  final List<Review> items;
  const ReviewPage(this.ratingAvg, this.ratingCount, this.histogram, this.items);

  factory ReviewPage.fromJson(Map<String, dynamic> j) {
    final h = (j['histogram'] as Map<String, dynamic>?) ?? const {};
    return ReviewPage(
      (j['ratingAvg'] as num? ?? 0).toDouble(),
      (j['ratingCount'] as num? ?? 0).toInt(),
      {for (var s = 1; s <= 5; s++) s: (h['$s'] as num? ?? 0).toInt()},
      [for (final r in (j['items'] as List? ?? const [])) Review.fromJson(r as Map<String, dynamic>)],
    );
  }
}

class ComplaintAttachment {
  final String from; // PATIENT | PHARMACIST
  final String content;
  final DateTime createdAt;
  const ComplaintAttachment(this.from, this.content, this.createdAt);
}

class Complaint {
  final String id;
  final String reference; // KN000001
  final String topic; // CONSULTATION | PAYMENT | TECHNICAL | OTHER
  final String reason;
  final String status; // OPEN | IN_PROGRESS | RESOLVED
  final String? adminNotes;
  final String? pharmacistName;
  final List<ComplaintAttachment> attachments;
  final DateTime createdAt;

  const Complaint(this.id, this.reference, this.topic, this.reason, this.status, this.adminNotes, this.pharmacistName,
      this.attachments, this.createdAt);

  factory Complaint.fromJson(Map<String, dynamic> j) => Complaint(
        '${j['id']}',
        '${j['reference']}',
        '${j['topic']}',
        '${j['reason']}',
        '${j['status']}',
        j['adminNotes'] as String?,
        j['pharmacistName'] as String?,
        [
          for (final a in (j['attachments'] as List? ?? const []))
            ComplaintAttachment('${a['from']}', '${a['content']}', DateTime.parse('${a['createdAt']}').toLocal()),
        ],
        DateTime.parse('${j['createdAt']}').toLocal(),
      );
}

class ConsultationException implements Exception {
  final int status; // mã HTTP; 0 = không tới được máy chủ
  final String message;
  const ConsultationException(this.status, this.message);
  @override
  String toString() => message;
}

/// uuid v4: app tự đặt id cho tin nhắn để gửi lại không thành tin thứ hai (DFOI-48 AC6).
String newMessageId([Random? random]) {
  final r = random ?? Random.secure();
  final b = List<int>.generate(16, (_) => r.nextInt(256));
  b[6] = (b[6] & 0x0f) | 0x40;
  b[8] = (b[8] & 0x3f) | 0x80;
  final h = b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();
  return '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-${h.substring(16, 20)}-${h.substring(20)}';
}

class ConsultationApi {
  static const expired = 'Phiên đăng nhập đã hết. Hãy đăng nhập lại.';
  static const busy = 'Máy chủ đang bận. Thử lại sau ít phút.';

  final http.Client _client;
  final String _baseUrl;
  final FutureOr<String?> Function() _accessToken;

  /// Render ngủ dậy mất ~30 s.
  final Duration timeout;

  ConsultationApi({
    http.Client? client,
    String baseUrl = aiBackendUrl,
    FutureOr<String?> Function()? accessToken,
    this.timeout = const Duration(seconds: 45),
  })  : _client = client ?? http.Client(),
        _baseUrl = baseUrl.trim().replaceAll(RegExp(r'/+$'), ''),
        _accessToken = accessToken ?? (() => Backend.ready ? Backend.auth.currentSession?.accessToken : null);

  Future<ConsultThread> thread(String sessionId, {DateTime? after}) async {
    final q = after == null ? '' : '?after=${Uri.encodeQueryComponent(after.toUtc().toIso8601String())}';
    final j = await _send('GET', '/api/v1/consultations/$sessionId/messages$q', null) as Map<String, dynamic>;
    return ConsultThread(
      ConsultSession.fromJson(j['session'] as Map<String, dynamic>),
      '${j['role']}',
      [for (final m in (j['messages'] as List? ?? const [])) ChatMessage.fromJson(m as Map<String, dynamic>)],
    );
  }

  Future<ChatMessage> send(String sessionId, String id, String content) async => ChatMessage.fromJson(
      await _send('POST', '/api/v1/consultations/$sessionId/messages', {'id': id, 'content': content}, expect: 201)
          as Map<String, dynamic>);

  /// `ACTIVE` để vào lại phiên đang dở (DFOI-29 AC5); `COMPLETED` để gắn vào khiếu nại.
  Future<List<ConsultSession>> mine(String status) async => [
        for (final s in await _send('GET', '/api/v1/consultations/mine?status=$status', null) as List)
          ConsultSession.fromJson(s as Map<String, dynamic>),
      ];

  Future<ConsultSession> end(String sessionId) async => ConsultSession.fromJson(
      await _send('POST', '/api/v1/consultations/$sessionId/end', const {}) as Map<String, dynamic>);

  Future<void> rate(String sessionId, int rating, String? feedback) =>
      _send('POST', '/api/v1/consultations/$sessionId/rating', {'rating': rating, 'feedback': feedback}, expect: 201);

  Future<ConsultNote> note(String sessionId) async =>
      ConsultNote.fromJson(await _send('GET', '/api/v1/consultations/$sessionId/note', null) as Map<String, dynamic>);

  Future<ConsultNote> saveNote(String sessionId, String content) async => ConsultNote.fromJson(
      await _send('PUT', '/api/v1/consultations/$sessionId/note', {'content': content}) as Map<String, dynamic>);

  Future<ReviewPage> reviews({int page = 0, int size = 20}) async => ReviewPage.fromJson(
      await _send('GET', '/api/v1/pharmacist/reviews?page=$page&size=$size', null) as Map<String, dynamic>);

  Future<Complaint> submitReport({
    required String topic,
    required String reason,
    String? sessionId,
    List<String> messageIds = const [],
  }) async =>
      Complaint.fromJson(await _send('POST', '/api/v1/reports',
          {'topic': topic, 'reason': reason, 'sessionId': sessionId, 'messageIds': messageIds}, expect: 201)
          as Map<String, dynamic>);

  Future<List<Complaint>> myReports() async => [
        for (final r in await _send('GET', '/api/v1/reports', null) as List) Complaint.fromJson(r as Map<String, dynamic>),
      ];

  /// Lời của máy chủ ('session not active', 'already rated'…) là tiếng Anh: đổi sang câu cho người dùng.
  static String explain(int status, String error) {
    if (status == 401) return expired;
    if (status == 404) return 'Không tìm thấy phiên tư vấn.';
    if (status == 403) return 'Bạn không có quyền với phiên tư vấn này.';
    if (error.startsWith('PAY_001')) return 'Chỉ đánh giá được sau khi phiên tư vấn kết thúc.';
    if (error == 'already rated') return 'Bạn đã đánh giá phiên này rồi.';
    if (error == 'session not active') return 'Phiên tư vấn đã kết thúc.';
    if (status == 400) return 'Nội dung chưa hợp lệ. Kiểm tra lại rồi gửi.';
    return busy;
  }

  Future<Object?> _send(String method, String path, Object? body, {int expect = 200}) async {
    final token = await _accessToken();
    if (token == null || token.isEmpty) throw const ConsultationException(401, expired);
    final http.Response res;
    try {
      final uri = Uri.parse('$_baseUrl$path');
      final headers = {'Authorization': 'Bearer $token', 'Content-Type': 'application/json'};
      res = await switch (method) {
        'POST' => _client.post(uri, headers: headers, body: jsonEncode(body)),
        'PUT' => _client.put(uri, headers: headers, body: jsonEncode(body)),
        _ => _client.get(uri, headers: headers),
      }
          .timeout(timeout);
    } catch (_) {
      throw const ConsultationException(0, busy);
    }
    // bodyBytes chứ không phải body: không có charset thì `http` đọc latin1.
    Object? decoded;
    try {
      decoded = res.bodyBytes.isEmpty ? null : jsonDecode(utf8.decode(res.bodyBytes));
    } catch (_) {
      decoded = null;
    }
    if (res.statusCode != expect) {
      final error = decoded is Map && decoded['error'] is String ? decoded['error'] as String : '';
      throw ConsultationException(res.statusCode, explain(res.statusCode, error));
    }
    return decoded;
  }
}
