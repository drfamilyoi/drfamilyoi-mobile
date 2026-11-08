// DFOI-374/375: số lượt gọi dược sĩ của người đang đăng nhập (098 `my_call_quota`). Đọc thẳng Supabase;
// chỉ máy chủ trừ/trả lượt. Màn hub của DFOI-376 (Huy) hiện [CallQuota.hubLabel].
import '../../pharmacist/data/backend.dart';

enum CallSource { trial, groupQuota, none }

class CallQuota {
  final CallSource source;
  final int trialRemaining, groupRemaining, maxCallMinutes;
  final DateTime? trialExpiresAt, groupCycleEndsAt;
  final bool memberAllowed, priorityMatching, canChoosePharmacist;
  final String? package;
  const CallQuota({
    required this.source,
    this.trialRemaining = 0,
    this.groupRemaining = 0,
    this.maxCallMinutes = 5,
    this.trialExpiresAt,
    this.groupCycleEndsAt,
    this.memberAllowed = true,
    this.priorityMatching = false,
    this.canChoosePharmacist = false,
    this.package,
  });

  bool get canCall => source != CallSource.none;

  String get hubLabel => switch (source) {
        CallSource.trial => 'Còn $trialRemaining lượt gọi thử',
        CallSource.groupQuota => 'Còn $groupRemaining lượt',
        CallSource.none when groupRemaining > 0 && !memberAllowed => 'Chủ nhóm đã tắt quyền dùng lượt của bạn',
        CallSource.none => 'Hết lượt gọi',
      };

  factory CallQuota.fromJson(Map<String, dynamic> j) {
    DateTime? t(Object? v) => v is String ? DateTime.parse(v).toLocal() : null;
    int n(String k) => (j[k] as num?)?.toInt() ?? 0;
    return CallQuota(
      source: switch (j['source']) { 'TRIAL' => CallSource.trial, 'GROUP_QUOTA' => CallSource.groupQuota, _ => CallSource.none },
      trialRemaining: n('trialRemaining'),
      groupRemaining: n('groupRemaining'),
      maxCallMinutes: (j['maxCallMinutes'] as num?)?.toInt() ?? 5,
      trialExpiresAt: t(j['trialExpiresAt']),
      groupCycleEndsAt: t(j['groupCycleEndsAt']),
      memberAllowed: j['memberAllowed'] != false,
      priorityMatching: j['priorityMatching'] == true,
      canChoosePharmacist: j['canChoosePharmacist'] == true,
      package: j['package'] as String?,
    );
  }
}

Future<CallQuota> myCallQuota() async =>
    CallQuota.fromJson(Map<String, dynamic>.from(await Backend.db.rpc('my_call_quota') as Map));
