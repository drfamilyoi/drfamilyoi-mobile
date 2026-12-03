// "Tư vấn ngay" offers expire after 30 seconds and move to the next pharmacist.
import 'dart:convert';

import 'package:drfamilyoi_mobile_pharmacist/features/consultation/call_quota.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/consultation_checkout_api.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/consultation_repository.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/plan_call_api.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/subscription/subscription_api.dart' show vnd;
import 'package:drfamilyoi_mobile_pharmacist/screens/consultation/consultation_payment_view.dart';
import 'package:drfamilyoi_mobile_pharmacist/screens/consultation/plan_call_waiting_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'dfoi_376_plan_quick_match_test.dart' show FakePlanCalls, fillSheet, openHub, quota;

PlanCallRequest quickReq(PlanCallStatus s, {
  int handoffs = 0,
  String? reason,
  bool paid = false,
  bool free = false,
  bool? canTryPaidFallback,
}) => PlanCallRequest(
      id: 'r1',
      status: s,
      remainingSeconds: 30,
      closeReason: reason,
      quick: true,
      handoffs: handoffs,
      paid: paid,
      free: free,
      canTryPaidFallback: canTryPaidFallback,
    );

Future<void> openQuick(WidgetTester t, FakePlanCalls api, {
  bool paid = false,
  Future<bool> Function(String)? hasPaidFallback,
}) async {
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
                hasPaidFallback: hasPaidFallback,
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

  testWidgets('an exhausted free search stays on the waiting screen and offers booking', (t) async {
    final api = FakePlanCalls()..created = quickReq(PlanCallStatus.open, free: true);
    api.details.add(quickReq(PlanCallStatus.expired, reason: 'NO_PHARMACIST', free: true));
    var checkedPaid = false;
    await openQuick(t, api, hasPaidFallback: (id) async {
      expect(id, 'r1');
      checkedPaid = true;
      return false;
    });
    await t.pump(const Duration(seconds: 3));
    await t.pumpAndSettle();
    expect(checkedPaid, isTrue);
    expect(find.text('Hiện chưa tìm được dược sĩ cho bạn'), findsOneWidget);
    expect(find.text('Bạn có muốn đặt lịch tư vấn không?'), findsOneWidget);
    expect(find.text('Đang tìm dược sĩ rảnh'), findsNothing);
    expect(find.text('result $planWaitPaidRequote'), findsNothing);
    expect(find.text('Tìm dược sĩ có phí'), findsNothing);
    expect(find.text('Tìm lại'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('plan-wait-book-ended')));
    await t.pumpAndSettle();
    expect(find.text('result $planWaitBookAfterSearch'), findsOneWidget);
    expect(api.calls, isNot(contains('cancel')));
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('an exhausted free search continues to the quote when paid candidates exist', (t) async {
    final api = FakePlanCalls()..created = quickReq(PlanCallStatus.open, free: true);
    api.details.add(quickReq(PlanCallStatus.expired, reason: 'NO_PHARMACIST', free: true));
    await openQuick(t, api, hasPaidFallback: (_) async => true);
    await t.pump(const Duration(seconds: 3));
    await t.pumpAndSettle();
    expect(find.text('result $planWaitPaidRequote'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('an exhausted continuation stays closed if the last pharmacist is shown as free', (t) async {
    final api = FakePlanCalls()..created = quickReq(PlanCallStatus.open);
    api.details.add(quickReq(
      PlanCallStatus.expired, reason: 'NO_PHARMACIST', free: true, canTryPaidFallback: false,
    ));
    await openQuick(t, api, hasPaidFallback: (_) async {
      fail('An exhausted continuation must not start another paid search');
    });
    await t.pump(const Duration(seconds: 3));
    await t.pumpAndSettle();
    expect(find.text('Hiện chưa tìm được dược sĩ cho bạn'), findsOneWidget);
    expect(find.byKey(const ValueKey('plan-wait-book-ended')), findsOneWidget);
  });

  testWidgets('booking after an unsuccessful quick search opens the pharmacist picker', (t) async {
    final api = FakePlanCalls()..created = quickReq(PlanCallStatus.open);
    api.details.add(quickReq(PlanCallStatus.expired, reason: 'NO_PHARMACIST'));
    await openHub(t, quota(CallSource.groupQuota, group: 3), api);
    await t.ensureVisible(find.byKey(const ValueKey('hub-quick-match')));
    await t.tap(find.byKey(const ValueKey('hub-quick-match')));
    await fillSheet(t);
    await t.pump(const Duration(seconds: 3));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('plan-wait-book-ended')));
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('plan-book-picker')), findsOneWidget);
    expect(api.calls, isNot(contains('cancel')));
  });

  for (final hasCalls in [true, false]) {
    testWidgets('free Quick Search explains the ${hasCalls ? 'quota' : 'payment'} fallback', (t) async {
      final api = FakePlanCalls()..created = quickReq(PlanCallStatus.open, free: true);
      api.details.add(quickReq(PlanCallStatus.expired, reason: 'NO_PHARMACIST', free: true));
      var fee = 0;
      await openHub(
        t,
        hasCalls ? quota(CallSource.groupQuota, group: 6) : quota(CallSource.none),
        api,
        quoteFee: () => fee,
      );
      final quickSearch = find.byKey(const ValueKey('hub-quick-match'));
      await t.ensureVisible(quickSearch);
      await t.tap(quickSearch);
      await fillSheet(t);
      fee = 10000;
      await t.pump(const Duration(seconds: 3));
      await t.pumpAndSettle();

      expect(find.text('Chưa tìm được dược sĩ miễn phí'), findsOneWidget);
      expect(find.text('Giá đã thay đổi'), findsNothing);
      expect(find.text('Quay lại'), findsOneWidget);
      expect(api.calls.where((call) => call == 'create'), hasLength(1));
      if (hasCalls) {
        expect(find.textContaining('chỉ dùng 1 lượt khi dược sĩ nhận yêu cầu'), findsOneWidget);
        await t.tap(find.text('Tiếp tục bằng 1 lượt'));
        await t.pump();
        await t.pump(const Duration(milliseconds: 400));
        await t.pump();
        expect(api.calls.where((call) => call == 'create'), hasLength(2));
      } else {
        expect(find.textContaining('phí tư vấn ${vnd(10000)}'), findsOneWidget);
        await t.tap(find.text('Xem thanh toán'));
        await t.pumpAndSettle();
        expect(find.byType(ConsultationPaymentView), findsOneWidget);
        expect(t.widget<ConsultationPaymentView>(find.byType(ConsultationPaymentView)).previousQuickSearchId, 'r1');
        expect(api.calls.where((call) => call == 'create'), hasLength(1));
      }
      await t.pumpWidget(const SizedBox());
    });
  }

  testWidgets('Tìm lại sends a fresh Quick Search with the original request details', (t) async {
    final api = FakePlanCalls()..created = quickReq(PlanCallStatus.open);
    api.details.add(quickReq(PlanCallStatus.expired, reason: 'NO_PHARMACIST'));
    await openHub(t, quota(CallSource.groupQuota, group: 3), api);
    await t.ensureVisible(find.byKey(const ValueKey('hub-quick-match')));
    await t.tap(find.byKey(const ValueKey('hub-quick-match')));
    await fillSheet(t, topic: 'Liều dùng', note: 'Ghi chú lần đầu');
    final original = api.lastNote;
    expect(original?.note, 'Ghi chú lần đầu');
    await t.pump(const Duration(seconds: 3));
    await t.pumpAndSettle();
    await t.tap(find.text('Tìm lại'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    await t.pump();
    expect(api.calls.where((call) => call == 'create'), hasLength(2));
    expect(api.lastNote, same(original));
    expect(find.byKey(const ValueKey('plan-request-sheet')), findsNothing);
    expect(find.text('Đang tìm dược sĩ rảnh'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('Tìm lại asks before sending when the new quote is higher', (t) async {
    final api = FakePlanCalls()..created = quickReq(PlanCallStatus.open);
    api.details.add(quickReq(PlanCallStatus.expired, reason: 'NO_PHARMACIST'));
    var fee = 45000;
    await openHub(t, quota(CallSource.groupQuota, group: 3), api, quoteFee: () => fee);
    await t.ensureVisible(find.byKey(const ValueKey('hub-quick-match')));
    await t.tap(find.byKey(const ValueKey('hub-quick-match')));
    await fillSheet(t);
    await t.pump(const Duration(seconds: 3));
    await t.pumpAndSettle();
    fee = 50000;
    await t.tap(find.text('Tìm lại'));
    await t.pumpAndSettle();
    expect(find.text('Giá đã thay đổi'), findsOneWidget);
    expect(api.calls.where((call) => call == 'create'), hasLength(1));
    await t.tap(find.text('Tiếp tục'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    await t.pump();
    expect(api.calls.where((call) => call == 'create'), hasLength(2));
    expect(find.byKey(const ValueKey('plan-request-sheet')), findsNothing);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('Tìm lại also reuses the request after reopening the waiting screen', (t) async {
    final api = FakePlanCalls()..created = quickReq(PlanCallStatus.open);
    await openHub(t, quota(CallSource.groupQuota, group: 3), api);
    final quickSearch = find.byKey(const ValueKey('hub-quick-match'));
    await t.ensureVisible(quickSearch);
    await t.tap(quickSearch);
    await fillSheet(t, note: 'Ghi chú khi chờ');
    final original = api.lastNote;
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();

    api.details.add(quickReq(PlanCallStatus.expired, reason: 'NO_PHARMACIST'));
    await t.ensureVisible(quickSearch);
    await t.tap(quickSearch);
    await t.pumpAndSettle();
    await t.tap(find.text('Tìm lại'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    await t.pump();
    expect(api.calls.where((call) => call == 'create'), hasLength(2));
    expect(api.lastNote, same(original));
    expect(find.byKey(const ValueKey('plan-request-sheet')), findsNothing);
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

  testWidgets('nobody left: Tìm lại restarts Quick Search with a fresh quote', (t) async {
    final api = FakePlanCalls()..created = quickReq(PlanCallStatus.open);
    api.details.add(quickReq(PlanCallStatus.expired, handoffs: 2, reason: 'NO_PHARMACIST'));
    await openQuick(t, api);
    await t.pump(const Duration(seconds: 3));
    await t.pump();
    expect(find.byKey(const ValueKey('plan-wait-retry')), findsNothing);
    expect(find.textContaining('Bạn chưa bị trừ lượt'), findsOneWidget);
    expect(find.byKey(const ValueKey('plan-wait-book-ended')), findsOneWidget);
    await t.tap(find.text('Tìm lại'));
    await t.pumpAndSettle();
    expect(find.text('result $planWaitRequote'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('paid quick that ran out shows the refund and offers booking', (t) async {
    final api = FakePlanCalls()..created = quickReq(PlanCallStatus.open, paid: true);
    api.details.add(quickReq(PlanCallStatus.expired, reason: 'NO_PHARMACIST', paid: true));
    await openQuick(t, api, paid: true);
    await t.pump(const Duration(seconds: 3));
    await t.pump();
    expect(find.textContaining('hoàn tự động'), findsOneWidget);
    expect(find.byKey(const ValueKey('plan-wait-book-ended')), findsOneWidget);
    expect(find.text('Tìm lại'), findsOneWidget);
    expect(find.text('Tìm dược sĩ có phí'), findsNothing);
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
    await plan.createQuoted(pharmacistId: 'p1', priceVersion: 1, autoVoice: false, note: const PlanRequestNote(topic: 'x'),
        quick: true, previousQuickSearchId: 'free-r1');
    await plan.createQuoted(pharmacistId: 'p1', priceVersion: 1, autoVoice: false, note: const PlanRequestNote(topic: 'x'));
    final pay = ConsultationCheckoutApi(
        client: client, baseUrl: Uri.parse('https://test.invalid'), identity: () => const ConsultationIdentity('u', 't'));
    // Only the request body matters here; the stub answer is not a full checkout.
    await pay.checkout(pharmacistId: 'p1', topic: 'x', gateway: 'VNPAY', priceVersion: 1,
        quick: true, previousQuickSearchId: 'free-r1').then((_) {}, onError: (_) {});
    expect(bodies[0]['quick'], isTrue);
    expect(bodies[0]['previousQuickSearchId'], 'free-r1');
    expect(bodies[1].containsKey('quick'), isFalse);
    expect(bodies[1].containsKey('previousQuickSearchId'), isFalse);
    expect(bodies[2]['quick'], isTrue);
    expect(bodies[2]['previousQuickSearchId'], 'free-r1');
  });
}
