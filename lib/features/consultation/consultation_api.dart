// Phòng tư vấn sau khi dược sĩ nhận ca (migration 065, BE ConsultationWorkspaceController):
// kết thúc + đánh giá, ghi chú riêng của dược sĩ, trang đánh giá, khiếu nại. Chat chữ không ở đây:
// nó là `ConsultationChatController` + `consultationRepository` (DFOI-239/240/241).
// consultation_sessions và chat_messages đã khoá với client (063), nên mọi thứ đi qua BE —
// không đọc Supabase trực tiếp ở đây.
import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import '../auth/session_guard.dart';

import '../../pharmacist/data/backend.dart';
import '../ai/ai_chat_api.dart' show aiBackendUrl;
import '../auth/device_id.dart';
import 'call/call_models.dart';
import 'consultation_models.dart' show consultationTopic;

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
  final String? pharmacistAvatarUrl, patientAvatarUrl;
  final DateTime? acceptedAt;
  final DateTime? endedAt;
  final String? endedBy;
  final int? rating;
  final bool? ratingEligible;

  const ConsultSession({
    required this.id,
    required this.status,
    required this.topic,
    this.requestNote,
    required this.patientId,
    required this.pharmacistId,
    required this.patientName,
    required this.pharmacistName,
    this.pharmacistAvatarUrl,
    this.patientAvatarUrl,
    this.acceptedAt,
    this.endedAt,
    this.endedBy,
    this.rating,
    this.ratingEligible,
  });

  bool get active => status == 'ACTIVE';
  bool get canRate => ratingEligible ?? (status == 'COMPLETED' && rating == null);

  factory ConsultSession.fromJson(Map<String, dynamic> j) => ConsultSession(
        id: '${j['id']}',
        status: '${j['status']}',
        topic: '${j['topic'] ?? ''}',
        requestNote: j['requestNote'] as String?,
        patientId: '${j['patientId'] ?? ''}',
        pharmacistId: '${j['pharmacistId'] ?? ''}',
        patientName: '${j['patientName'] ?? ''}',
        pharmacistName: '${j['pharmacistName'] ?? ''}',
        pharmacistAvatarUrl: j['pharmacistAvatarUrl'] as String?,
        patientAvatarUrl: j['patientAvatarUrl'] as String?,
        acceptedAt: _time(j['acceptedAt']),
        endedAt: _time(j['endedAt']),
        endedBy: j['endedBy'] as String?,
        rating: (j['rating'] as num?)?.toInt(),
        ratingEligible: j['canRate'] as bool?,
      );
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
  final DateTime? ratedAt;
  final String patientFirstName;
  const Review(this.sessionId, this.rating, this.feedback, this.topic, this.ratedAt, this.patientFirstName);

  factory Review.fromJson(Map<String, dynamic> j) => Review('${j['sessionId']}', (j['rating'] as num).toInt(),
      j['feedback'] as String?, '${j['topic'] ?? ''}', DateTime.tryParse('${j['ratedAt']}')?.toLocal(),
      '${j['patientFirstName'] ?? 'Bệnh nhân'}');
}

class ReviewPage {
  final double ratingAvg;
  final int ratingCount;
  final Map<int, int> histogram; // sao → số lượt
  final List<Review> items;
  final bool? hasMore;
  const ReviewPage(this.ratingAvg, this.ratingCount, this.histogram, this.items, {this.hasMore});

  factory ReviewPage.fromJson(Map<String, dynamic> j) {
    final h = (j['histogram'] as Map<String, dynamic>?) ?? const {};
    return ReviewPage(
      (j['ratingAvg'] as num? ?? 0).toDouble(),
      (j['ratingCount'] as num? ?? 0).toInt(),
      {for (var s = 1; s <= 5; s++) s: (h['$s'] as num? ?? 0).toInt()},
      [for (final r in (j['items'] as List? ?? const [])) Review.fromJson(r as Map<String, dynamic>)],
      hasMore: j['hasMore'] as bool?,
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
        consultationTopic(j['topic']),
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

class ConsultationApi implements CallBackend {
  static const expired = 'Phiên đăng nhập đã hết. Hãy đăng nhập lại.';
  static const busy = 'Máy chủ đang bận. Thử lại sau ít phút.';

  final http.Client _client;
  final String _baseUrl;
  final FutureOr<String?> Function() _accessToken;

  /// Render ngủ dậy mất ~30 s.
  final Duration timeout;
  final String? Function()? accountId;

  ConsultationApi({
    http.Client? client,
    String baseUrl = aiBackendUrl,
    FutureOr<String?> Function()? accessToken,
    this.timeout = const Duration(seconds: 45),
    this.accountId,
  })  : _client = client ?? SessionGuardClient(),
        _baseUrl = baseUrl.trim().replaceAll(RegExp(r'/+$'), ''),
        _accessToken = accessToken ?? (() => Backend.ready ? Backend.auth.currentSession?.accessToken : null);

  /// `ACTIVE` để vào lại phiên đang dở (DFOI-29 AC5); `COMPLETED` để gắn vào khiếu nại.
  Future<List<ConsultSession>> mine(String status) async => [
        for (final s in await _send('GET', '/api/v1/consultations/mine?status=$status', null) as List)
          ConsultSession.fromJson(s as Map<String, dynamic>),
      ];

  /// Một phiên của chính người gọi, kèm `rating` (S35, S42). Tìm trong 50 phiên gần nhất mỗi
  /// trạng thái của `/mine` — S35/S42 chỉ mở phiên vừa kết thúc hoặc đang dở.
  Future<ConsultSession> session(String sessionId) async {
    for (final status in const ['COMPLETED', 'ACTIVE']) {
      for (final s in await mine(status)) {
        if (s.id == sessionId) return s;
      }
    }
    throw ConsultationException(404, explain(404, ''));
  }

  Future<ConsultSession> end(String sessionId) async => ConsultSession.fromJson(
      await _send('POST', '/api/v1/consultations/$sessionId/end', const {}) as Map<String, dynamic>);

  Future<void> rate(String sessionId, int rating, String? feedback) =>
      _send('POST', '/api/v1/consultations/$sessionId/rating', {'rating': rating, 'feedback': feedback}, expect: 201);

  Future<ConsultNote> note(String sessionId) async =>
      ConsultNote.fromJson(await _send('GET', '/api/v1/consultations/$sessionId/note', null) as Map<String, dynamic>);

  Future<ConsultNote> saveNote(String sessionId, String content) async => ConsultNote.fromJson(
      await _send('PUT', '/api/v1/consultations/$sessionId/note', {'content': content}) as Map<String, dynamic>);

  static const emrEnded = 'Phiên đã kết thúc — không còn quyền xem hồ sơ.';

  /// Hồ sơ bệnh nhân cho dược sĩ của phiên ACTIVE (DFOI-28, JSON thô không bọc). 403 = phiên đã
  /// kết thúc hoặc không phải dược sĩ của phiên: quyền xem hết ngay khi phiên hết.
  Future<Map<String, dynamic>> emr(String sessionId) async {
    try {
      return await _send('GET', '/api/v1/consultations/$sessionId/emr', null) as Map<String, dynamic>;
    } on ConsultationException catch (e) {
      if (e.status == 403) throw const ConsultationException(403, emrEnded);
      rethrow;
    }
  }

  Future<ReviewPage> reviews({int page = 0, int size = 20, int? minRating, int? maxRating}) async => ReviewPage.fromJson(
      await _send('GET', '/api/v1/pharmacist/reviews?page=$page&size=$size'
          '${minRating == null ? '' : '&minRating=$minRating'}'
          '${maxRating == null ? '' : '&maxRating=$maxRating'}', null,
          explainer: _explainReviewLoad) as Map<String, dynamic>);

  Future<Map<String, dynamic>> reviewHistory(String id, {String after = '0'}) async =>
      await _send('GET', '/api/v1/pharmacist/reviews/${Uri.encodeComponent(id)}/history?after=$after', null,
          explainer: _explainReviewLoad)
          as Map<String, dynamic>;

  static String _explainReviewLoad(int status, String error) => switch (status) {
    0 => 'Không thể kết nối để tải đánh giá. Kiểm tra kết nối mạng rồi thử lại.',
    502 || 503 || 504 => 'Không thể tải đánh giá do máy chủ không phản hồi. Vui lòng thử lại.',
    _ => explain(status, error),
  };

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

  // Cuộc gọi (DFOI-56/255): thân trả về là map phẳng, không bọc {code,message,data}.
  @override
  Future<CallInfo> startCall(String sessionId, String type) async => CallInfo.fromJson(
      await _send('POST', '/api/v1/consultations/$sessionId/calls', {'type': type}, expect: 201, explainer: explainStart)
          as Map<String, dynamic>);

  @override
  Future<CallInfo> joinCall(String callId) async => CallInfo.fromJson(await _send(
      'POST', '/api/v1/calls/$callId/join', {'deviceId': await deviceId()},
      explainer: _explainJoin) as Map<String, dynamic>);

  /// deviceId (DFOI-362): máy chưa nghe gác/đóng màn sau khi máy khác của mình đã nghe thì máy chủ bỏ qua.
  /// reason 'BUSY' (DFOI-370): máy này đang bận cuộc khác nên bỏ cuộc gọi đến; bên gọi được báo đúng lý do.
  @override
  Future<void> endCall(String callId, {String? reason}) async =>
      _send('POST', '/api/v1/calls/$callId/end', {'deviceId': await deviceId(), 'reason': ?reason});

  /// DFOI-367: mọi cuộc gọi của phiên, cũ trước. Thân trả về là map phẳng như /calls.
  Future<CallLog> callLog(String sessionId) async =>
      CallLog.fromJson(await _send('GET', '/api/v1/consultations/$sessionId/calls', null) as Map<String, dynamic>);

  /// DFOI-377: "Gia hạn" — trừ thêm 1 lượt; trả nhật ký mới (có plan).
  Future<CallLog> extendPlanCall(String sessionId) async => CallLog.fromJson(await _send(
      'POST', '/api/v1/consultations/$sessionId/extend', const {}, explainer: _explainExtend) as Map<String, dynamic>);

  static String _explainExtend(int status, String error) => switch (status) {
        401 => expired,
        409 when error.contains('no quota') => 'Nhóm đã hết lượt gọi, không gia hạn được.',
        409 when error.contains('already') => 'Cuộc gọi này đã được gia hạn một lần.',
        409 => 'Cuộc gọi đã hết giờ.',
        403 => 'Không gia hạn được cuộc gọi này.',
        _ => 'Chưa gia hạn được. Vui lòng thử lại.',
      };

  // DFOI-359: kiểm duyệt chuyên môn (BE của DFOI-357/358). JSON phẳng.
  Future<Map<String, dynamic>> clinicalQueue(String tab, {int page = 1, int size = 20}) async =>
      await _send('GET', '/api/v1/clinical-reviews?tab=$tab&page=$page&size=$size', null, explainer: _explainReview)
          as Map<String, dynamic>;
  Future<Map<String, dynamic>> clinicalCase(String id) async =>
      await _send('GET', '/api/v1/clinical-reviews/$id', null, explainer: _explainReview) as Map<String, dynamic>;
  Future<void> clinicalClaim(String id) async =>
      _send('POST', '/api/v1/clinical-reviews/$id/claim', const {}, explainer: _explainReview);
  Future<void> clinicalAssess(String id, String finding, String rationale) async => _send(
      'POST', '/api/v1/clinical-reviews/$id/assessment', {'finding': finding, 'rationale': rationale},
      expect: 201, explainer: _explainReview);
  Future<void> clinicalRequestInfo(String id, String notes) async =>
      _send('POST', '/api/v1/clinical-reviews/$id/request-info', {'notes': notes}, explainer: _explainReview);

  static String _explainReview(int status, String error) => switch (status) {
        401 => expired,
        403 when error.contains('Conflict of interest') => 'Bạn không thể kiểm duyệt ca của chính mình.',
        403 when error.contains('reviewer role') => 'Tài khoản chưa được cấp quyền kiểm duyệt chuyên môn.',
        403 => 'Ca này đã được dược sĩ khác nhận.',
        404 => 'Không tìm thấy ca khiếu nại.',
        409 when error.contains('dược sĩ khác') => 'Ca này đã được dược sĩ khác nhận.',
        409 => 'Admin đã ra quyết định; đánh giá không sửa được nữa.',
        400 => error.isEmpty ? 'Nội dung chưa hợp lệ.' : error,
        _ => busy,
      };

  /// Lời của máy chủ là tiếng Anh ('forbidden: session is not active'…): đổi theo mã HTTP.
  /// DFOI-370: `callee busy <ROLE>` (409) và `callee unreachable [ROLE]` (422) cùng một câu theo vai.
  static String explainStart(int status, String error) {
    if ((status == 409 && error.startsWith('callee busy')) || status == 422) {
      return calleeBusyMessage(calleeIsPatient: error.contains('PATIENT'));
    }
    return switch (status) {
      401 => expired,
      403 => 'Chỉ gọi được khi phiên tư vấn đang diễn ra.',
      409 => 'Phiên này đang có một cuộc gọi khác. Thử lại sau ít phút.',
      503 => 'Máy chủ chưa bật tính năng gọi. Không thể kết nối cuộc gọi. Vui lòng thử lại sau.',
      _ => 'Không thể kết nối cuộc gọi. Vui lòng thử lại sau.',
    };
  }

  static String _explainJoin(int status, String error) => switch (status) {
        401 => expired,
        409 when error.contains('another device') => answeredElsewhereMessage,
        409 => callOverMessage,
        _ => callFailedMessage,
      };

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

  Future<Object?> _send(String method, String path, Object? body,
      {int expect = 200, String Function(int status, String error) explainer = explain}) async {
    final actor = accountId?.call();
    final token = await _accessToken();
    if (actor != accountId?.call()) throw const ConsultationException(401, expired);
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
      throw ConsultationException(0, explainer(0, ''));
    }
    if (actor != accountId?.call()) throw const ConsultationException(401, expired);
    // bodyBytes chứ không phải body: không có charset thì `http` đọc latin1.
    Object? decoded;
    try {
      decoded = res.bodyBytes.isEmpty ? null : jsonDecode(utf8.decode(res.bodyBytes));
    } catch (_) {
      decoded = null;
    }
    if (res.statusCode != expect) {
      // Hai dạng lỗi của BE: {error} (HttpError) và {code, message, data}.
      final error = decoded is Map && decoded['error'] is String
          ? decoded['error'] as String
          : decoded is Map && decoded['message'] is String
              ? decoded['message'] as String
              : '';
      throw ConsultationException(res.statusCode, explainer(res.statusCode, error));
    }
    return decoded;
  }
}
