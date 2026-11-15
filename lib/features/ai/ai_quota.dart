// Hạn mức tin nhắn trợ lý AI theo gói (DFOI-318, migrations/102). Chỉ để hiển thị:
// BE giữ bộ đếm và tự chặn (429 AI_QUOTA_EXHAUSTED) trước khi gọi Gemini.
import 'package:supabase_flutter/supabase_flutter.dart';

/// Một túi tin nhắn. [pool] OWN | GROUP | FREE, [period] DAY | WEEK. [resetsAt] null
/// = cửa sổ Miễn phí chưa mở (đếm 7 ngày từ tin đầu tiên).
class AiQuotaLine {
  final String pool;
  final int limit, used, remaining;
  final String period;
  final DateTime? resetsAt;
  const AiQuotaLine({
    required this.pool,
    required this.limit,
    required this.used,
    required this.remaining,
    required this.period,
    this.resetsAt,
  });

  static AiQuotaLine? fromJson(Object? j) {
    if (j is! Map) return null;
    int n(String k) => j[k] is num ? (j[k] as num).toInt() : 0;
    return AiQuotaLine(
      pool: '${j['pool'] ?? ''}',
      limit: n('limit'),
      used: n('used'),
      remaining: n('remaining'),
      period: j['period'] == 'WEEK' ? 'WEEK' : 'DAY',
      resetsAt: j['resetsAt'] is String ? DateTime.tryParse(j['resetsAt'] as String) : null,
    );
  }
}

/// `my_ai_quota()`: [own] là gói riêng (OWN) hoặc Miễn phí (FREE); [group] là túi chung của nhóm.
class AiQuota {
  final String plan;
  final String? upgradeTo;
  final bool isHost, aiBlockedByHost;
  final AiQuotaLine? own, group;
  const AiQuota({
    required this.plan,
    this.upgradeTo,
    this.isHost = false,
    this.aiBlockedByHost = false,
    this.own,
    this.group,
  });

  static AiQuota? fromJson(Object? j) {
    if (j is! Map) return null;
    return AiQuota(
      plan: '${j['plan'] ?? 'FREE'}',
      upgradeTo: j['upgradeTo'] is String ? j['upgradeTo'] as String : null,
      isHost: j['isHost'] == true,
      aiBlockedByHost: j['aiBlockedByHost'] == true,
      own: AiQuotaLine.fromJson(j['own']),
      group: AiQuotaLine.fromJson(j['group']),
    );
  }
}

/// Thân 429 `AI_QUOTA_EXHAUSTED` của BE.
class AiQuotaExhausted {
  final String? pool, period, plan, upgradeTo;
  final int? limit;
  final DateTime? resetsAt;
  const AiQuotaExhausted({this.pool, this.period, this.plan, this.upgradeTo, this.limit, this.resetsAt});

  static const code = 'AI_QUOTA_EXHAUSTED';

  /// null khi không phải 429 của hạn mức (vd. 429 "too many requests" của cap theo giờ).
  static AiQuotaExhausted? fromJson(Object? j) {
    if (j is! Map || j['code'] != code) return null;
    String? s(String k) => j[k] is String ? j[k] as String : null;
    return AiQuotaExhausted(
      pool: s('pool'),
      period: s('period'),
      plan: s('plan'),
      upgradeTo: s('upgradeTo'),
      limit: j['limit'] is num ? (j['limit'] as num).toInt() : null,
      resetsAt: s('resetsAt') == null ? null : DateTime.tryParse(s('resetsAt')!),
    );
  }
}

// ---------------------------------------------------------------- chữ hiển thị

/// Giờ Việt Nam, bất kể múi giờ của máy.
DateTime _vn(DateTime t) => t.toUtc().add(const Duration(hours: 7));
String _pad2(int n) => n.toString().padLeft(2, '0');

/// (110) Cả gói ngày lẫn tuần đều cuộn từ tin đầu tiên: "đặt lại 14:32, 16/11"; cửa sổ chưa mở thì nói rõ.
String aiResetText(String period, DateTime? resetsAt) {
  if (resetsAt == null) {
    return period == 'DAY' ? 'đặt lại 24 giờ sau tin nhắn đầu tiên' : 'đặt lại 7 ngày sau tin nhắn đầu tiên';
  }
  return 'đặt lại ${_stamp(resetsAt)}';
}

/// "14:32, 16/11" theo giờ VN.
String _stamp(DateTime at) {
  final t = _vn(at);
  return '${_pad2(t.hour)}:${_pad2(t.minute)}, ${_pad2(t.day)}/${_pad2(t.month)}';
}

String _span(String period) => period == 'WEEK' ? 'trong 7 ngày' : 'trong 24 giờ';

/// Các dòng dưới header S28 (AC2):
///   gói riêng:            "Còn 3/15 tin nhắn trong 24 giờ · đặt lại 09:15, 13/11"
///   Miễn phí:             "Còn 2/5 tin nhắn trong 7 ngày · đặt lại 14:32, 16/11"
///   chủ nhóm:             "Còn 22/30 tin nhắn trong 24 giờ · dùng chung cả nhóm · đặt lại 09:15, 13/11"
///   thành viên có cả hai: "Gói của bạn: còn 3/15 …" + "Nhóm còn 22/30 tin nhắn trong 24 giờ"
///   chưa ai nhắn:         "… · đặt lại 24 giờ sau tin nhắn đầu tiên"
List<String> aiQuotaLines(AiQuota q) {
  final own = q.own, group = q.group;
  String count(AiQuotaLine l) => '${l.remaining}/${l.limit} tin nhắn ${_span(l.period)}';
  final lines = <String>[
    if (q.isHost && group != null)
      'Còn ${count(group)} · dùng chung cả nhóm · ${aiResetText(group.period, group.resetsAt)}'
    else if (own != null && group != null) ...[
      'Gói của bạn: còn ${count(own)} · ${aiResetText(own.period, own.resetsAt)}',
      'Nhóm còn ${count(group)}',
    ] else if (group != null)
      'Nhóm còn ${count(group)} · ${aiResetText(group.period, group.resetsAt)}'
    else if (own != null)
      'Còn ${count(own)} · ${aiResetText(own.period, own.resetsAt)}',
  ];
  if (q.aiBlockedByHost) lines.add('Chủ nhóm đã tắt trợ lý AI dùng chung cho bạn.');
  return lines;
}

/// Câu trong hộp thoại hết lượt (AC3–AC5, AC15).
String aiLimitMessage(AiQuotaExhausted e) {
  final group = e.pool == 'GROUP' ? ' của nhóm' : '';
  final used = e.limit == null ? 'hết tin nhắn' : 'hết ${e.limit} tin nhắn';
  final span = e.period == 'WEEK' ? 'trong 7 ngày này' : 'trong 24 giờ này';
  // (110) Cả hai cuộn từ tin đầu tiên: lượt mới có đúng lúc cửa sổ hết.
  final reset = e.resetsAt == null ? '' : ' Lượt mới có lúc ${_stamp(e.resetsAt!)}.';
  return 'Bạn đã dùng $used$group $span với trợ lý AI.$reset '
      'Kiểm tra tương tác thuốc vẫn dùng bình thường.';
}

/// Nút nâng cấp: Miễn phí → "Nâng cấp", Gia đình → "Nâng cấp lên Sức khỏe là Vàng", Vàng → không có.
String? aiUpgradeLabel(AiQuotaExhausted e) {
  if (e.upgradeTo == null) return null;
  return e.plan == 'FREE' || e.plan == null ? 'Nâng cấp' : 'Nâng cấp lên Sức khỏe là Vàng';
}

/// `rpc('my_ai_quota')`. Lỗi gì (chưa chạy 102, mất mạng) cũng trả null: S28 chỉ ẩn dòng hạn mức.
Future<AiQuota?> loadMyAiQuota() async {
  try {
    return AiQuota.fromJson(await Supabase.instance.client.rpc('my_ai_quota'));
  } catch (_) {
    return null;
  }
}
