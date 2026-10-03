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

  Future<List<AiChatSession>> list() async {
    final rows = await _db
        .from('ai_chat_sessions')
        .select('id, title, preview, message_count, updated_at')
        .order('updated_at', ascending: false);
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

  /// Theo thứ tự chèn (`id` bigint). Đọc hàng hỏng theo luật của
  /// [AiReply.fromJson]: dựng lại đúng dạng JSON của BE rồi giao cho nó.
  Future<List<AiTurn>> messages(String sessionId) async {
    final rows = await _db
        .from('ai_chat_messages')
        .select('role, content, risk, citations, unverified, ask_pharmacist')
        .eq('session_id', sessionId)
        .order('id', ascending: true);
    return [
      for (final r in rows)
        if (r['role'] == 'user')
          AiTurn.user(r['content'] as String)
        else
          AiTurn.assistant(AiReply.fromJson({
            'reply': r['content'],
            'risk': r['risk'],
            'citations': r['citations'],
            'unverified': r['unverified'],
            'actions': [if (r['ask_pharmacist'] == true) 'ASK_PHARMACIST'],
          })),
    ];
  }

  /// Tiêu đề cắt còn ≤ 200 ký tự (ràng buộc của cột).
  Future<String> createSession(String title) async {
    final t = title.trim();
    final row = await _db
        .from('ai_chat_sessions')
        .insert({'title': t.length > 200 ? t.substring(0, 200) : t})
        .select('id')
        .single();
    return row['id'] as String;
  }

  /// Một lần insert hai dòng: hoặc có cả cặp hỏi–đáp, hoặc không có gì.
  Future<void> saveExchange(String sessionId, String question, AiReply reply) =>
      _db.from('ai_chat_messages').insert([
        {'session_id': sessionId, 'role': 'user', 'content': question},
        {
          'session_id': sessionId,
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
      ]);

  Future<void> delete(String sessionId) =>
      _db.from('ai_chat_sessions').delete().eq('id', sessionId);

  Future<void> deleteAll() =>
      _db.from('ai_chat_sessions').delete().eq('user_id', _uid);
}
