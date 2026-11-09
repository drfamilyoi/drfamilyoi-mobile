import 'package:drfamilyoi_mobile_pharmacist/features/family/plan_sharing.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('parses family_plan_overview', () {
    final o = PlanSharing.fromJson({
      'groupId': 'g', 'callsRemaining': 5, 'cycleEndsAt': '2026-12-09T03:00:00Z',
      'aiPool': {'limit': 30, 'used': 4, 'remaining': 26, 'period': 'DAY', 'resetsAt': '2026-11-10T17:00:00Z'},
      'members': [
        {'id': 'm1', 'name': 'Con', 'callsUsed': 1, 'aiToday': 3, 'aiChat': false, 'planCalls': true, 'locked': false},
      ],
    });
    expect(o.callsRemaining, 5);
    expect(o.aiRemaining, 26);
    expect(o.members.single.aiChat, isFalse);
    expect(o.members.single.usageLine, 'Đã dùng 1 lượt gọi tháng này · 3 tin nhắn AI hôm nay');
  });

  test('host on Free has no AI pool', () {
    final o = PlanSharing.fromJson({'groupId': 'g', 'callsRemaining': 0, 'aiPool': null, 'members': []});
    expect(o.aiRemaining, isNull);
  });
}
