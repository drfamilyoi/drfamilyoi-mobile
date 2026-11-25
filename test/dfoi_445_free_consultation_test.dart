// DFOI-445: tư vấn miễn phí — nút ở S31, màn chờ gửi `free`, không ai nhận thì gợi ý đặt lịch / trả phí.
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/call_quota.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/plan_call_api.dart';
import 'package:drfamilyoi_mobile_pharmacist/screens/consultation/plan_call_waiting_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'dfoi_376_plan_quick_match_test.dart' show FakePlanCalls, openHub, quota;

void main() {
  testWidgets('the waiting view sends free and no pharmacist', (t) async {
    final api = FakePlanCalls();
    await t.pumpWidget(const MaterialApp(home: SizedBox()));
    await t.pumpWidget(MaterialApp(home: PlanCallWaitingView(api: api, free: true)));
    await t.pump();
    expect(api.lastFree, isTrue);
    expect(api.lastPharmacistId, isNull);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('AC5: nobody takes free sessions → booking or the paid list, no retry loop', (t) async {
    final api = FakePlanCalls()..createError = const PlanCallFailure(409, 'no free pharmacist');
    String? popped = 'unset';
    await t.pumpWidget(MaterialApp(
      home: Builder(
        builder: (c) => TextButton(
          onPressed: () async => popped = await Navigator.of(c).push<String>(
            MaterialPageRoute(builder: (_) => PlanCallWaitingView(api: api, free: true)),
          ),
          child: const Text('go'),
        ),
      ),
    ));
    await t.tap(find.text('go'));
    await t.pumpAndSettle();
    expect(find.text('Hiện chưa có dược sĩ nhận tư vấn miễn phí'), findsOneWidget);
    expect(find.byKey(const ValueKey('plan-wait-retry')), findsNothing);
    await t.tap(find.byKey(const ValueKey('plan-wait-free-book')));
    await t.pumpAndSettle();
    expect(popped, planWaitBookInstead);
  });

  testWidgets('S31 shows the free button even with no plan calls left', (t) async {
    await openHub(t, quota(CallSource.none), FakePlanCalls());
    expect(find.byKey(const ValueKey('hub-free-consult')), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });
}
