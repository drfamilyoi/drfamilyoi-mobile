// DFOI-374/375: số lượt gọi dược sĩ của người đang đăng nhập (098 `my_call_quota`). Đọc thẳng Supabase;
// chỉ máy chủ trừ/trả lượt. Hub S31 hiện [CallQuota.hubLabel] cạnh "Gọi dược sĩ ngay" (DFOI-376).
import '../../pharmacist/data/backend.dart';

enum CallSource { trial, groupQuota, none }

class CallQuota {
  final CallSource source;
  final int trialRemaining, groupRemaining, maxCallMinutes;
  final DateTime? trialExpiresAt, groupCycleEndsAt;
  final bool memberAllowed;

  /// (110) Lượt thử chỉ cho người đang ở gói Miễn phí; false thì app không hiện dòng lượt thử.
  final bool trialEligible;
  final String? package;
  const CallQuota({
    required this.source,
    this.trialRemaining = 0,
    this.groupRemaining = 0,
    this.maxCallMinutes = 5,
    this.trialExpiresAt,
    this.groupCycleEndsAt,
    this.memberAllowed = true,
    this.trialEligible = true,
    this.package,
  });

  bool get canCall => source != CallSource.none;

  String get hubLabel => switch (source) {
    CallSource.trial => 'Còn $trialRemaining lượt gọi thử',
    CallSource.groupQuota => 'Còn $groupRemaining lượt',
    CallSource.none when groupRemaining > 0 && !memberAllowed =>
      'Chủ nhóm đã tắt quyền dùng lượt của bạn',
    CallSource.none => 'Hết lượt gọi',
  };

  factory CallQuota.fromJson(Map<String, dynamic> j) {
    DateTime? t(Object? v) => v is String ? DateTime.parse(v).toLocal() : null;
    int n(String k) => (j[k] as num?)?.toInt() ?? 0;
    return CallQuota(
      source: switch (j['source']) {
        'TRIAL' => CallSource.trial,
        'GROUP_QUOTA' => CallSource.groupQuota,
        _ => CallSource.none,
      },
      trialRemaining: n('trialRemaining'),
      groupRemaining: n('groupRemaining'),
      maxCallMinutes: (j['maxCallMinutes'] as num?)?.toInt() ?? 5,
      trialExpiresAt: t(j['trialExpiresAt']),
      groupCycleEndsAt: t(j['groupCycleEndsAt']),
      memberAllowed: j['memberAllowed'] != false,
      trialEligible: j['trialEligible'] != false, // máy chủ trước 110 không gửi: như cũ
      package: j['package'] as String?,
    );
  }
}

Future<CallQuota> myCallQuota() async => CallQuota.fromJson(
  Map<String, dynamic>.from(await Backend.db.rpc('my_call_quota') as Map),
);

/// DFOI-375: lượt gọi thử trên hub S31.
enum TrialView { available, locked, hidden }

class TrialOffer {
  /// `public.users.phone` đã có: 088 chỉ chép số đã xác minh OTP sang, và 098 cấp lượt thử theo cột này.
  final bool phoneVerified;
  final CallQuota quota;
  const TrialOffer({required this.phoneVerified, required this.quota});

  /// Còn lượt thì hiện (AC1). Chưa có số thì khoá (AC3). Có số mà 0 lượt — số đã dùng ở tài khoản khác
  /// (AC2), đã dùng hết hoặc hết hạn 30 ngày (AC6) — thì không hiện gì.
  TrialView get view => !quota.trialEligible
      ? TrialView.hidden
      : quota.trialRemaining > 0
      ? TrialView.available
      : phoneVerified
      ? TrialView.hidden
      : TrialView.locked;

  /// "Còn 3 lượt gọi thử · hết hạn 09/12"; túi từ 127 hạn 9999-12-31 = không hết hạn, không ghi hạn.
  String get label {
    final end = quota.trialExpiresAt;
    final base = 'Còn ${quota.trialRemaining} lượt gọi thử';
    if (end == null || end.year >= 9999) return base;
    String two(int v) => v.toString().padLeft(2, '0');
    return '$base · hết hạn ${two(end.day)}/${two(end.month)}';
  }
}

abstract class TrialOfferReader {
  Future<TrialOffer> read();
}

class SupabaseTrialOfferReader implements TrialOfferReader {
  const SupabaseTrialOfferReader();
  @override
  Future<TrialOffer> read() async {
    final uid = Backend.uid;
    if (uid == null) throw StateError('not signed in');
    final values = await Future.wait<Object?>([
      myCallQuota(),
      Backend.db.from('users').select('phone').eq('id', uid).maybeSingle(),
    ]);
    final phone = (values[1] as Map?)?['phone'] as String?;
    return TrialOffer(
      phoneVerified: phone != null && phone.isNotEmpty,
      quota: values[0] as CallQuota,
    );
  }
}
