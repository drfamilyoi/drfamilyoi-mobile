// Lịch sử trò chuyện S28 trên Supabase (migrations/033). RLS own-row; `user_id`
// để cột tự điền bằng auth.uid(), chỉ lọc theo nó ở deleteAll.
import 'package:supabase_flutter/supabase_flutter.dart';

import 'ai_chat_api.dart';

/// Một dòng ở S50. [updatedAt] là giờ máy.
class AiChatSession {
  final String id;
  final String title;
  final String? preview;
  final int messageCount;
  final DateTime updatedAt;

  const AiChatSession({
    required this.id,
    required this.title,
    required this.preview,
    required this.messageCount,
    required this.updatedAt,
  });
}

class AiChatStore {
  final SupabaseClient? _client;
  final String Function()? _userId;

  /// Mặc định lấy Supabase lúc gọi, không phải lúc dựng — test không cần
  /// khởi tạo Supabase.
  AiChatStore({SupabaseClient? client, String Function()? userId})
      : _client = client,
        _userId = userId;

  SupabaseClient get _db => _client ?? Supabase.instance.client;
  String get _uid => (_userId ?? () => _db.auth.currentUser!.id)();

  /// Một trang của S50 (DFOI-471). Trang đủ [limit] dòng thì có thể còn trang sau.
  static const pageSize = 30;

  /// Mới nhất trước; [before] = `updatedAt` của dòng cuối trang trước.
  // ponytail: cursor chỉ theo updated_at — hai phiên trùng đúng micro giây ở mép trang thì sót một, thêm id vào cursor nếu gặp.
  Future<List<AiChatSession>> list({int limit = pageSize, DateTime? before}) async {
    var q = _db.from('ai_chat_sessions').select('id, title, preview, message_count, updated_at');
    if (before != null) q = q.lt('updated_at', before.toUtc().toIso8601String());
    final rows = await q.order('updated_at', ascending: false).limit(limit);
    return [
      for (final r in rows)
        AiChatSession(
          id: r['id'] as String,
          title: r['title'] as String,
          preview: r['preview'] as String?,
          messageCount: r['message_count'] as int,
          updatedAt: DateTime.parse(r['updated_at'] as String).toLocal(),
        ),
    ];
  }

  /// Huy hiệu số phiên ở S28: đếm riêng, không theo trang.
  Future<int> count() async => await _db.from('ai_chat_sessions').count(CountOption.exact);

  /// Theo thứ tự chèn (`id` bigint). Đọc hàng hỏng theo luật của
  /// [AiReply.fromJson]: dựng lại đúng dạng JSON của BE rồi giao cho nó.
  Future<List<AiTurn>> messages(String sessionId) async {
    final rows = await _db
        .from('ai_chat_messages')
        .select('id, role, content, risk, citations, unverified, ask_pharmacist, '
            'ai_message_feedback(vote, reason, note)')
        .eq('session_id', sessionId)
        .order('id', ascending: true);
    return [
      for (final r in rows)
        if (r['role'] == 'user')
          AiTurn.user(r['content'] as String)
        else
          AiTurn.assistant(
            AiReply.fromJson({
              'reply': r['content'],
              'risk': r['risk'],
              'citations': r['citations'],
              'unverified': r['unverified'],
              'actions': [if (r['ask_pharmacist'] == true) 'ASK_PHARMACIST'],
            }),
            id: r['id'] as int,
            feedback: _feedback(r['ai_message_feedback']),
          ),
    ];
  }

  /// Khoá ngoại duy nhất nên PostgREST trả map; chấp nhận cả list. Rỗng/null =
  /// chưa bình chọn.
  static AiFeedback? _feedback(Object? e) {
    final m = e is List ? (e.isEmpty ? null : e.first) : e;
    if (m is! Map || m['vote'] is! String) return null;
    return AiFeedback(m['vote'] as String,
        reason: m['reason'] as String?, note: m['note'] as String?);
  }

  /// Tiêu đề cắt còn ≤ 200 ký tự (ràng buộc của cột).
  Future<String> createSession(String title, {String? requestId}) async {
    final t = title.trim();
    final body = {'id': ?requestId, 'title': t.length > 200 ? t.substring(0, 200) : t};
    final table = _db.from('ai_chat_sessions');
    if (requestId != null) {
      final row = await table.upsert(body, onConflict: 'id', ignoreDuplicates: true).select('id').maybeSingle();
      if (row != null) return row['id'] as String;
      // RLS still requires the caller to own a session when recovering a lost response.
      final existing = await table.select('id').eq('id', requestId).single();
      return existing['id'] as String;
    }
    final row = await table.insert(body).select('id').single();
    return row['id'] as String;
  }

  /// Một lần insert hai dòng: hoặc có cả cặp hỏi–đáp, hoặc không có gì. Trả id
  /// dòng assistant (chọn theo role, không theo thứ tự trả về).
  ///
  /// Hai dòng phải đủ cùng một bộ khoá: insert nhiều dòng của postgrest-dart
  /// gửi `columns` và điền NULL cho khoá dòng nào thiếu, mà `citations`,
  /// `unverified`, `ask_pharmacist` là NOT NULL.
  Future<int> saveExchange(String sessionId, String question, AiReply reply, {String? exchangeId}) async {
    final table = _db.from('ai_chat_messages');
    final body = [
      {
        'session_id': sessionId,
        'exchange_id': ?exchangeId,
        'role': 'user',
        'content': question,
        'risk': null,
        'citations': [],
        'unverified': [],
        'ask_pharmacist': false,
      },
      {
        'session_id': sessionId,
        'exchange_id': ?exchangeId,
        'role': 'assistant',
        'content': reply.reply,
        'risk': reply.risk,
        'citations': [
          for (final c in reply.citations)
            {'type': c.type, 'id': c.id, 'label': c.label},
        ],
        'unverified': reply.unverified,
        'ask_pharmacist': reply.askPharmacist,
      },
    ];
    if (exchangeId != null) {
      final List<Map<String, dynamic>> rows;
      try {
        rows = await table.upsert(body, onConflict: 'session_id,exchange_id,role', ignoreDuplicates: true).select('id, role');
      } on PostgrestException catch (e) {
        // DB without 198 (no exchange_id column): save as before, without the duplicate guard on retry.
        if (e.code != 'PGRST204' && e.code != '42703' && e.code != '42P10') rethrow;
        return saveExchange(sessionId, question, reply);
      }
      final assistant = rows.where((r) => r['role'] == 'assistant').firstOrNull;
      if (assistant != null) return assistant['id'] as int;
      final existing = await table.select('id').eq('session_id', sessionId)
          .eq('exchange_id', exchangeId).eq('role', 'assistant').single();
      return existing['id'] as int;
    }
    final rows = await table.insert(body).select('id, role');
    return rows.firstWhere((r) => r['role'] == 'assistant')['id'] as int;
  }

  /// null = bỏ phiếu. Không gửi `user_id` (cột tự điền). Luôn gửi reason/note:
  /// phiếu 'up' mà còn reason cũ thì check của DB từ chối.
  Future<void> setFeedback(int messageId, AiFeedback? f) => f == null
      ? _db.from('ai_message_feedback').delete().eq('message_id', messageId)
      : _db.from('ai_message_feedback').upsert({
          'message_id': messageId,
          'vote': f.vote,
          'reason': f.vote == 'down' ? f.reason : null,
          'note': f.vote == 'down' ? f.note : null,
        }, onConflict: 'message_id,user_id');

  Future<void> delete(String sessionId) =>
      _db.from('ai_chat_sessions').delete().eq('id', sessionId);

  Future<void> deleteAll() =>
      _db.from('ai_chat_sessions').delete().eq('user_id', _uid);
}
