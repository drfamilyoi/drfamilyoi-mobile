// "Tư vấn ngay" offers expire after 30 seconds and move to the next pharmacist.
import 'dart:convert';

import 'package:drfamilyoi_mobile_pharmacist/features/consultation/consultation_checkout_api.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/consultation_repository.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/plan_call_api.dart';
import 'package:drfamilyoi_mobile_pharmacist/screens/consultation/plan_call_waiting_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'dfoi_376_plan_quick_match_test.dart' show FakePlanCalls;

PlanCallRequest quickReq(PlanCallStatus s, {int handoffs = 0, String? reason, bool paid = false, bool free = false}) => PlanCallRequest(
      id: 'r1',
      status: s,
      remainingSeconds: 30,
      closeReason: reason,
      quick: true,
      handoffs: handoffs,
      paid: paid,
      free: free,
    );

Future<void> openQuick(WidgetTester t, FakePlanCalls api, {bool paid = false}) async {
  GoogleFonts.config.allowRuntimeFetching = false;
  await t.pumpWidget(MaterialApp(
    home: Builder(
      builder: (c) => Scaffold(
        body: TextButton(
          onPressed: () async {
            final r = await Navigator.of(c).push<String>(MaterialPageRoute(
              builder: (_) => PlanCallWaitingView(
                api: api,
                pharmacistId: 'p1',
                quick: true,
                paid: paid,
                resumeRequestId: paid ? 'r1' : null,
                createRequest: paid ? null : () async => api.created,
              ),
            ));
            if (c.mounted) ScaffoldMessenger.of(c).showSnackBar(SnackBar(content: Text('result $r')));
          },
          child: const Text('go'),
        ),
      ),
    ),
  ));
  await t.tap(find.text('go'));
  await t.pump();
  await t.pump();
}

void main() {
  testWidgets('quick wait explains the 30-second handoff and shows when it moved', (t) async {
    final api = FakePlanCalls()..created = quickReq(PlanCallStatus.open);
    api.details.addAll([quickReq(PlanCallStatus.open, handoffs: 1)]);
    await openQuick(t, api);
    expect(find.textContaining('sau 30 giây'), findsOneWidget);
    expect(find.byKey(const ValueKey('plan-wait-handoff')), findsNothing);
    await t.pump(const Duration(seconds: 3));
    await t.pump();
    expect(find.text('Đã chuyển sang dược sĩ khác.'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('an exhausted free search returns to the quote without charging', (t) async {
    final api = FakePlanCalls()..created = quickReq(PlanCallStatus.open, free: true);
    api.details.add(quickReq(PlanCallStatus.expired, reason: 'NO_PHARMACIST', free: true));
    await openQuick(t, api);
    await t.pump(const Duration(seconds: 3));
    await t.pumpAndSettle();
    expect(find.text('result $planWaitPaidRequote'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('an acceptance push prompts an immediate status check', (t) async {
    final api = FakePlanCalls()..created = quickReq(PlanCallStatus.open);
    api.details.add(const PlanCallRequest(
      id: 'r1', status: PlanCallStatus.accepted, sessionId: 's1',
    ));
    await openQuick(t, api);
    notifyPlanCallPush('r1', accepted: true);
    await t.pumpAndSettle();
    expect(find.text('result s1'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('nobody left: "Tìm lại" pops the requote result, no plain retry', (t) async {
    final api = FakePlanCalls()..created = quickReq(PlanCallStatus.open);
    api.details.add(quickReq(PlanCallStatus.expired, handoffs: 2, reason: 'NO_PHARMACIST'));
    await openQuick(t, api);
    await t.pump(const Duration(seconds: 3));
    await t.pump();
    expect(find.byKey(const ValueKey('plan-wait-retry')), findsNothing);
    expect(find.textContaining('bạn xem giá trước khi gửi'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('plan-wait-requote')));
    await t.pumpAndSettle();
    expect(find.text('result $planWaitRequote'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('paid quick that ran out says the money comes back and still offers "Tìm lại"', (t) async {
    final api = FakePlanCalls()..created = quickReq(PlanCallStatus.open, paid: true);
    api.details.add(quickReq(PlanCallStatus.expired, reason: 'NO_PHARMACIST', paid: true));
    await openQuick(t, api, paid: true);
    await t.pump(const Duration(seconds: 3));
    await t.pump();
    expect(find.textContaining('hoàn tự động'), findsOneWidget);
    expect(find.byKey(const ValueKey('plan-wait-requote')), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });

  test('createQuoted and checkout send quick only when asked', () async {
    final bodies = <Map<String, dynamic>>[];
    final client = MockClient((r) async {
      bodies.add(jsonDecode(r.body) as Map<String, dynamic>);
      return http.Response(
          r.url.path.endsWith('/checkout')
              ? jsonEncode({'code': 0, 'data': {'paymentId': 'p', 'reference': 'R', 'amount': 1, 'gateway': 'VNPAY', 'checkoutUrl': 'https://x'}})
              : jsonEncode({'id': 'r1', 'status': 'OPEN'}),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'});
    });
    final plan = HttpPlanCallApi(
        client: client, baseUrl: Uri.parse('https://test.invalid'), identity: () => const ConsultationIdentity('u', 't'));
    await plan.createQuoted(pharmacistId: 'p1', priceVersion: 1, autoVoice: false, note: const PlanRequestNote(topic: 'x'), quick: true);
    await plan.createQuoted(pharmacistId: 'p1', priceVersion: 1, autoVoice: false, note: const PlanRequestNote(topic: 'x'));
    final pay = ConsultationCheckoutApi(
        client: client, baseUrl: Uri.parse('https://test.invalid'), identity: () => const ConsultationIdentity('u', 't'));
    // Only the request body matters here; the stub answer is not a full checkout.
    await pay.checkout(pharmacistId: 'p1', topic: 'x', gateway: 'VNPAY', priceVersion: 1, quick: true).then((_) {}, onError: (_) {});
    expect(bodies[0]['quick'], isTrue);
    expect(bodies[1].containsKey('quick'), isFalse);
    expect(bodies[2]['quick'], isTrue);
  });
}
