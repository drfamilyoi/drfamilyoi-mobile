// DFOI-378 · Chủ nhóm xem và bật/tắt phần gói dùng chung cho từng thành viên (migration 104).
// Chỉ số đếm và ngày — không bao giờ nội dung tư vấn hay trò chuyện AI.
import '../../pharmacist/data/backend.dart';

enum PlanFeature { aiChat, planCalls }

class PlanSharingMember {
  final String id, name;
  final int callsUsed, aiToday;
  final bool aiChat, planCalls, locked;
  const PlanSharingMember({
    required this.id,
    required this.name,
    required this.callsUsed,
    required this.aiToday,
    required this.aiChat,
    required this.planCalls,
    required this.locked,
  });
  factory PlanSharingMember.fromJson(Map<String, dynamic> j) => PlanSharingMember(
        id: '${j['id']}',
        name: '${j['name'] ?? 'Thành viên'}',
        callsUsed: (j['callsUsed'] as num? ?? 0).toInt(),
        aiToday: (j['aiToday'] as num? ?? 0).toInt(),
        aiChat: j['aiChat'] != false,
        planCalls: j['planCalls'] != false,
        locked: j['locked'] == true,
      );
  PlanSharingMember copyWith({bool? aiChat, bool? planCalls}) => PlanSharingMember(
        id: id,
        name: name,
        callsUsed: callsUsed,
        aiToday: aiToday,
        aiChat: aiChat ?? this.aiChat,
        planCalls: planCalls ?? this.planCalls,
        locked: locked,
      );
  String get usageLine => 'Đã dùng $callsUsed lượt gọi tháng này · $aiToday tin nhắn AI hôm nay';
}

class PlanSharing {
  final int callsRemaining;
  final DateTime? cycleEndsAt;
  final int? aiRemaining, aiLimit;
  final List<PlanSharingMember> members;
  const PlanSharing({
    required this.callsRemaining,
    required this.cycleEndsAt,
    required this.aiRemaining,
    required this.aiLimit,
    required this.members,
  });
  PlanSharing withMember(PlanSharingMember m) => PlanSharing(
        callsRemaining: callsRemaining,
        cycleEndsAt: cycleEndsAt,
        aiRemaining: aiRemaining,
        aiLimit: aiLimit,
        members: [for (final x in members) x.id == m.id ? m : x],
      );
  factory PlanSharing.fromJson(Map<String, dynamic> j) {
    final ai = j['aiPool'] as Map<String, dynamic>?;
    return PlanSharing(
      callsRemaining: (j['callsRemaining'] as num? ?? 0).toInt(),
      cycleEndsAt: DateTime.tryParse('${j['cycleEndsAt'] ?? ''}')?.toLocal(),
      aiRemaining: (ai?['remaining'] as num?)?.toInt(),
      aiLimit: (ai?['limit'] as num?)?.toInt(),
      members: [
        for (final m in (j['members'] as List? ?? const []))
          PlanSharingMember.fromJson(Map<String, dynamic>.from(m as Map)),
      ],
    );
  }
}

abstract interface class PlanSharingApi {
  Future<PlanSharing> overview();
  Future<void> set(String memberId, PlanFeature feature, bool enabled);
}

class SupabasePlanSharingApi implements PlanSharingApi {
  const SupabasePlanSharingApi();
  @override
  Future<PlanSharing> overview() async =>
      PlanSharing.fromJson(Map<String, dynamic>.from(await Backend.db.rpc('family_plan_overview') as Map));
  @override
  Future<void> set(String memberId, PlanFeature feature, bool enabled) => Backend.db.rpc('set_family_feature', params: {
        'p_member': memberId,
        'p_feature': feature == PlanFeature.aiChat ? 'AI_CHAT' : 'PLAN_CALLS',
        'p_enabled': enabled,
      });
}
