import 'package:drfamilyoi_mobile_pharmacist/features/consultation/call/call_models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('plan block parses; paid sessions have none', () {
    final log = CallLog.fromJson({
      'calls': [], 'count': 0, 'totalConnectedSeconds': 0,
      'plan': {'source': 'GROUP_QUOTA', 'callMinutes': 5, 'units': 1, 'limitSeconds': 300, 'usedSeconds': 120, 'canExtend': true},
    });
    expect(log.plan!.limitSeconds, 300);
    expect(log.plan!.canExtend, isTrue);
    expect(CallLog.fromJson({'calls': [], 'plan': null}).plan, isNull);
  });

  test('remaining time runs down from the server reading', () {
    const p = PlanAllowance(source: 'TRIAL', callMinutes: 5, units: 1, limitSeconds: 300, usedSeconds: 240, canExtend: true);
    final at = DateTime(2026, 11, 7, 10);
    expect(planRemainingSeconds(p, at, at), 60);
    expect(planRemainingSeconds(p, at, at.add(const Duration(seconds: 15))), 45);
    expect(planRemainingSeconds(p, at, at.add(const Duration(minutes: 5))), 0); // không âm
    expect(planWarning(90), 'Cuộc gọi sẽ kết thúc sau 01:30');
    expect(planWarning(45), 'Cuộc gọi sẽ kết thúc sau 00:45');
    expect(planWarning(91), isNull);
  });
}
