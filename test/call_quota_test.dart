import 'package:drfamilyoi_mobile_pharmacist/features/consultation/call_quota.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('parses my_call_quota', () {
    final q = CallQuota.fromJson({
      'source': 'GROUP_QUOTA', 'trialRemaining': 0, 'trialExpiresAt': null, 'groupRemaining': 3,
      'groupCycleEndsAt': '2026-12-07T03:00:00Z', 'memberAllowed': true, 'package': 'FAMILY',
      'maxCallMinutes': 5, 'priorityMatching': false, 'canChoosePharmacist': false,
    });
    expect(q.source, CallSource.groupQuota);
    expect(q.groupRemaining, 3);
    expect(q.canCall, isTrue);
    expect(q.hubLabel, 'Còn 3 lượt');
  });

  test('trial first, then none', () {
    expect(CallQuota.fromJson({'source': 'TRIAL', 'trialRemaining': 2, 'groupRemaining': 4}).hubLabel,
        'Còn 2 lượt gọi thử');
    final none = CallQuota.fromJson({'source': 'NONE', 'groupRemaining': 2, 'memberAllowed': false});
    expect(none.canCall, isFalse);
    expect(none.hubLabel, 'Chủ nhóm đã tắt quyền dùng lượt của bạn');
    expect(CallQuota.fromJson({'source': 'NONE'}).hubLabel, 'Hết lượt gọi');
  });
}
