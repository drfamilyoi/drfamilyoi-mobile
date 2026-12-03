// POST /ai/chat trên BE Spring Boot (S28). BE giữ key Gemini và tra dữ liệu
// thuốc trước khi trả lời; app chỉ gửi hội thoại và hiện kết quả.
import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import '../auth/session_guard.dart';

import '../../pharmacist/data/backend.dart';
import 'ai_quota.dart';

/// Mặc định là Render, để build không có `env.json` vẫn hỏi được trợ lý.
const aiBackendUrl = String.fromEnvironment('BACKEND_BASE_URL',
    defaultValue: 'https://drfamilyoi-backend.onrender.com');

/// Phiếu 👍/👎 của người dùng cho một câu trả lời (migrations/034).
class AiFeedback {
  final String vote; // 'up' | 'down'
  final String? reason; // WRONG | IRRELEVANT | UNCLEAR | OTHER — chỉ khi 'down'
  final String? note;
  const AiFeedback(this.vote, {this.reason, this.note});
}

/// Một lượt trong hội thoại. [error] chỉ có ở lượt user gửi hỏng. [id] và
/// [feedback] chỉ có ở lượt assistant; [id] null cho tới khi đã lưu.
class AiTurn {
  final String role; // 'user' | 'assistant'
  final String text;
  final AiReply? reply;
  final String? error;
  final int? id;
  final AiFeedback? feedback;

  const AiTurn.user(this.text, {this.error})
      : role = 'user',
        reply = null,
        id = null,
        feedback = null;

  AiTurn.assistant(AiReply r, {this.id, this.feedback})
      : role = 'assistant',
        text = r.reply,
        reply = r,
        error = null;

  AiTurn withId(int id) => AiTurn.assistant(reply!, id: id, feedback: feedback);

  /// null = bỏ phiếu.
  AiTurn withFeedback(AiFeedback? f) => AiTurn.assistant(reply!, id: id, feedback: f);
}

class AiCitation {
  final String type; // 'monograph' | 'drug'
  final String id;
  final String label;
  const AiCitation(this.type, this.id, this.label);
}

/// `AiReply` của BE. [schedule] và [trace] không lưu vào lịch sử (033): mở lại
/// phiên cũ thì thẻ lịch nhắc không còn.
class AiReply {
  final String reply;
  final String risk; // NONE | CAUTION | HIGH
  final List<AiCitation> citations;
  final List<String> unverified;
  final bool askPharmacist;

  /// DFOI-46: lịch trợ lý đã soạn, cùng khoá với route args của S19 cộng `op`.
  final Map<String, dynamic>? schedule;

  /// Nhật ký agent — S30 hiện.
  final List<String> trace;

  const AiReply({
    required this.reply,
    this.risk = 'NONE',
    this.citations = const [],
    this.unverified = const [],
    this.askPharmacist = false,
    this.schedule,
    this.trace = const [],
  });

  factory AiReply.fromJson(Map<String, dynamic> j) {
    final reply = j['reply'];
    if (reply is! String || reply.isEmpty) throw const FormatException('reply');
    List<dynamic> list(String key) => j[key] is List ? j[key] as List : const [];
    final risk = j['risk'];
    return AiReply(
      reply: reply,
      // Như BE: không hiểu thì coi là cần thận trọng, không bao giờ hạ xuống NONE.
      risk: const {'NONE', 'CAUTION', 'HIGH'}.contains(risk) ? risk as String : 'CAUTION',
      citations: [
        for (final c in list('citations'))
          if (c is Map && c['label'] is String)
            AiCitation('${c['type'] ?? ''}', '${c['id'] ?? ''}', c['label'] as String),
      ],
      unverified: [for (final u in list('unverified')) if (u is String) u],
      askPharmacist: list('actions').contains('ASK_PHARMACIST'),
      schedule: j['schedule'] is Map<String, dynamic> ? j['schedule'] as Map<String, dynamic> : null,
      trace: [for (final t in list('trace')) if (t is String) t],
    );
  }
}

class AiChatException implements Exception {
  final String message;

  /// 502: máy chủ không gọi được Gemini. Gửi lại một lần bằng `send(..., fallback: true)`.
  final bool reroute;
  const AiChatException(this.message, {this.reroute = false});
  @override
  String toString() => message;
}

/// 429 vì đã dùng hết tin nhắn của gói (DFOI-318) — khác 429 của giới hạn theo giờ.
class AiQuotaExhaustedException extends AiChatException {
  final AiQuotaExhausted quota;
  AiQuotaExhaustedException(this.quota) : super(aiLimitMessage(quota));
}

class AiChatApi {
  static const expired = 'Phiên đăng nhập đã hết hạn. Vui lòng đăng nhập lại.';
  static const tooMany = 'Bạn đã hỏi khá nhiều. Vui lòng thử lại sau ít phút.';
  static const off = 'Trợ lý chưa được bật trên máy chủ.';
  static const invalid = 'Câu hỏi không hợp lệ.';
  static const busy = 'Trợ lý đang bận. Vui lòng thử lại.';
  static const rerouting = 'Đang thử lại qua đường truyền khác…';

  final http.Client _client;
  final String _baseUrl;
  final FutureOr<String?> Function() _accessToken;

  /// Render ngủ dậy mất ~30 s, agent thêm ~10 s.
  final Duration timeout;

  AiChatApi({
    http.Client? client,
    String baseUrl = aiBackendUrl,
    FutureOr<String?> Function()? accessToken,
    this.timeout = const Duration(seconds: 60),
  })  : _client = client ?? SessionGuardClient(),
        _baseUrl = baseUrl.trim().replaceAll(RegExp(r'/+$'), ''),
        _accessToken = accessToken ??
            (() => Backend.ready ? Backend.auth.currentSession?.accessToken : null);

  /// [fallback]: máy chủ gọi Gemini qua đường thứ hai (`X-AI-Route`, BE `GEMINI_FALLBACK_URL`).
  Future<AiReply> send(List<AiTurn> turns, {bool fallback = false}) async {
    final token = await _accessToken();
    if (token == null || token.isEmpty) throw const AiChatException(expired);
    try {
      final res = await _client
          .post(
            Uri.parse('$_baseUrl/ai/chat'),
            headers: {
              'Authorization': 'Bearer $token',
              'Content-Type': 'application/json',
              if (fallback) 'X-AI-Route': 'fallback',
            },
            body: jsonEncode({
              'messages': [for (final t in turns) {'role': t.role, 'content': t.text}],
            }),
          )
          .timeout(timeout);
      if (res.statusCode == 429) {
        final q = AiQuotaExhausted.fromJson(_json(res));
        if (q != null) throw AiQuotaExhaustedException(q);
      }
      if (res.statusCode == 502) throw const AiChatException(busy, reroute: true);
      if (res.statusCode != 200) throw AiChatException(_messageFor(res.statusCode));
      // bodyBytes chứ không phải body: không có charset thì `http` đọc latin1.
      final decoded = jsonDecode(utf8.decode(res.bodyBytes));
      if (decoded is! Map<String, dynamic>) throw const FormatException();
      return AiReply.fromJson(decoded);
    } on AiChatException {
      rethrow;
    } catch (_) {
      // Timeout, mạng, JSON hỏng: người dùng làm được đúng một việc là thử lại.
      throw const AiChatException(busy);
    }
  }

  static Object? _json(http.Response res) {
    try {
      return jsonDecode(utf8.decode(res.bodyBytes));
    } catch (_) {
      return null;
    }
  }

  static String _messageFor(int status) => switch (status) {
        401 => expired,
        429 => tooMany,
        503 => off,
        400 => invalid,
        _ => busy,
      };
}
