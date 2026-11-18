// Migration 130: tìm nhanh trả phí — người hết lượt trả trước một phiên, rồi mọi dược sĩ đang trực thấy yêu cầu.
import 'dart:convert';

import 'package:drfamilyoi_mobile_pharmacist/features/consultation/call_quota.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/consultation_checkout_api.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/consultation_models.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/consultation_repository.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/plan_call_api.dart';
import 'package:drfamilyoi_mobile_pharmacist/screens/consultation/consultation_payment_view.dart';
import 'package:drfamilyoi_mobile_pharmacist/screens/consultation/plan_call_waiting_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'dfoi_376_plan_quick_match_test.dart' show FakePlanCalls, openHub, quota, fillSheet;

const _json = {'content-type': 'application/json; charset=utf-8'};

/// POST checkout answers [checkoutBody]; GET /payments/pay-1 answers [statuses] in order, then the last one.
(ConsultationCheckoutApi, List<http.Request>) _api({
  int checkoutStatus = 201,
  Map<String, dynamic>? checkoutBody,
  List<Map<String, dynamic>> statuses = const [{'status': 'PENDING'}],
}) {
  final sent = <http.Request>[];
  var i = 0;
  final client = MockClient((req) async {
    sent.add(req);
    if (req.url.path == '/api/v1/consultations/checkout') {
      return http.Response(
          jsonEncode(checkoutBody ??
              {
                'code': 0,
                'message': 'OK',
                'data': {
                  'paymentId': 'pay-1', 'reference': 'DFOI9', 'amount': 50000, 'fee': {'feeVnd': 50000},
                  'holdExpiresAt': null, 'gateway': 'VNPAY', 'checkoutUrl': 'https://gw.test/pay', 'qrCode': null,
                },
              }),
          checkoutStatus,
          headers: _json);
    }
    final s = statuses[i < statuses.length - 1 ? i++ : statuses.length - 1];
    return http.Response(jsonEncode({'paymentId': 'pay-1', ...s}), 200, headers: _json);
  });
  return (
    ConsultationCheckoutApi(
        client: client, baseUrl: Uri.parse('https://be.test'), identity: () => const ConsultationIdentity('u1', 'tok')),
    sent
  );
}

/// Opens [view] above a launcher; returns what the route popped with.
Future<List<Object?>> _open(WidgetTester t, Widget view) async {
  t.view.physicalSize = const Size(390, 1400);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  final popped = <Object?>[];
  await t.pumpWidget(MaterialApp(
      home: Builder(
          builder: (context) => TextButton(
              onPressed: () async => popped.add(await Navigator.of(context).push(MaterialPageRoute(builder: (_) => view))),
              child: const Text('open')))));
  await t.tap(find.text('open'));
  await t.pumpAndSettle();
  return popped;
}

/// The payment and waiting screens spin forever: never pumpAndSettle while they wait.
Future<void> _tick(WidgetTester t, [int times = 6]) async {
  for (var i = 0; i < times; i++) {
    await t.pump(const Duration(milliseconds: 20));
  }
}

ConsultationPaymentView _quickView(ConsultationCheckoutApi api) => ConsultationPaymentView(
      api: api,
      pharmacistName: 'Dược sĩ đang trực',
      fee: const ConsultationFee(feeVnd: 50000),
      topic: 'Đau đầu',
      poll: const Duration(milliseconds: 10),
      openUrl: (_) async => true,
    );

void main() {
  GoogleFonts.config.allowRuntimeFetching = false;
  setUp(() => TestWidgetsFlutterBinding.instance.platformDispatcher.accessibilityFeaturesTestValue =
      const FakeAccessibilityFeatures(disableAnimations: true));
  tearDown(() => TestWidgetsFlutterBinding.instance.platformDispatcher.clearAccessibilityFeaturesTestValue());

  group('api', () {
    test('checkout không có dược sĩ thì không gửi khoá pharmacistId', () async {
      final (api, sent) = _api();
      await api.checkout(topic: 'Đau đầu', gateway: 'VNPAY');
      final body = jsonDecode(sent.single.body) as Map<String, dynamic>;
      expect(body.containsKey('pharmacistId'), isFalse);
      expect(body['topic'], 'Đau đầu');
    });

    test('trạng thái thanh toán đọc planRequestId', () async {
      final (api, _) = _api(statuses: [{'status': 'PAID', 'planRequestId': 'r1'}]);
      final s = await api.status('pay-1');
      expect((s.status, s.planRequestId, s.sessionId), ('PAID', 'r1', null));
    });

    test('yêu cầu dùng lượt đọc cờ paid', () {
      expect(PlanCallRequest.fromJson({'id': 'r1', 'status': 'OPEN', 'paid': true}).paid, isTrue);
      expect(PlanCallRequest.fromJson({'id': 'r1', 'status': 'OPEN'}).paid, isFalse);
    });
  });

  group('màn thanh toán', () {
    testWidgets('tìm nhanh: tiêu đề "Dược sĩ đang trực", PAID kèm yêu cầu thì trả planRequestId', (t) async {
      final (api, _) = _api(statuses: [{'status': 'PENDING'}, {'status': 'PAID', 'planRequestId': 'r1'}]);
      final popped = await _open(t, _quickView(api));
      expect(find.text('Dược sĩ đang trực'), findsOneWidget);
      await t.tap(find.text('Thanh toán 50.000₫'));
      await _tick(t, 12);
      await t.pumpAndSettle();
      expect(popped.single, isA<ConsultationPaid>().having((p) => p.planRequestId, 'planRequestId', 'r1'));
    });

    testWidgets('không ai đang trực (4004): câu riêng, ở lại màn', (t) async {
      final (api, _) = _api(checkoutStatus: 409, checkoutBody: {'code': 4004, 'message': 'no pharmacist on duty'});
      await _open(t, _quickView(api));
      await t.tap(find.text('Thanh toán 50.000₫'));
      await _tick(t);
      expect(find.text('Hiện chưa có dược sĩ nào đang trực. Hãy thử lại sau ít phút hoặc đặt lịch.'), findsOneWidget);
    });

    testWidgets('đang có yêu cầu/phiên khác (4016)', (t) async {
      final (api, _) = _api(checkoutStatus: 409, checkoutBody: {'code': 4016, 'message': 'request or session already open'});
      await _open(t, _quickView(api));
      await t.tap(find.text('Thanh toán 50.000₫'));
      await _tick(t);
      expect(find.text('Bạn đang có một yêu cầu hoặc phiên tư vấn khác. Hãy hoàn tất nó trước.'), findsOneWidget);
    });
  });

  group('màn chờ đã trả phí', () {
    Future<void> openPaidWaiting(WidgetTester t, FakePlanCalls api) => _open(
        t,
        PlanCallWaitingView(
          api: api,
          resumeRequestId: 'r1',
          paid: true,
          pollEvery: const Duration(milliseconds: 10),
        )).then((_) {});

    testWidgets('đang chờ: nói về hoàn tiền, không nói về lượt', (t) async {
      final api = FakePlanCalls();
      await openPaidWaiting(t, api);
      await _tick(t);
      expect(find.textContaining('tiền được hoàn tự động'), findsOneWidget);
      expect(find.textContaining('lượt'), findsNothing);
      await t.pumpWidget(const SizedBox());
    });

    testWidgets('hết hạn: báo hoàn tiền, không có "Thử lại"', (t) async {
      final api = FakePlanCalls()
        ..details.add(const PlanCallRequest(id: 'r1', status: PlanCallStatus.expired, paid: true));
      await openPaidWaiting(t, api);
      await _tick(t, 10);
      expect(find.text('Hiện chưa có dược sĩ rảnh'), findsOneWidget);
      expect(find.text('Tiền sẽ được hoàn tự động về phương thức thanh toán ban đầu.'), findsOneWidget);
      expect(find.byKey(const ValueKey('plan-wait-retry')), findsNothing);
      await t.pumpWidget(const SizedBox());
    });

    testWidgets('mở lại từ nền: cờ paid của máy chủ cũng đủ', (t) async {
      final api = FakePlanCalls()
        ..details.add(const PlanCallRequest(id: 'r1', status: PlanCallStatus.cancelled, paid: true));
      await _open(t, PlanCallWaitingView(api: api, resumeRequestId: 'r1', pollEvery: const Duration(milliseconds: 10)));
      await _tick(t, 10);
      expect(find.text('Đã huỷ yêu cầu'), findsOneWidget);
      expect(find.byKey(const ValueKey('plan-wait-retry')), findsNothing);
      await t.pumpWidget(const SizedBox());
    });
  });

  group('hub', () {
    testWidgets('hết lượt + có người trực → "Gọi dược sĩ ngay · giá", không có nút dùng lượt', (t) async {
      await openHub(t, quota(CallSource.none), FakePlanCalls());
      expect(find.byKey(const ValueKey('hub-quick-match')), findsNothing);
      expect(find.byKey(const ValueKey('hub-paid-quick-match')), findsOneWidget);
      expect(find.text('Gọi dược sĩ ngay · 45.000₫'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
    });

    testWidgets('còn lượt → không có nút trả phí', (t) async {
      await openHub(t, quota(CallSource.groupQuota, group: 3), FakePlanCalls());
      expect(find.byKey(const ValueKey('hub-paid-quick-match')), findsNothing);
      await t.pumpWidget(const SizedBox());
    });

    testWidgets('bấm: bảng yêu cầu bản trả phí rồi sang màn thanh toán tìm nhanh, không gọi plan-calls', (t) async {
      final api = FakePlanCalls();
      await openHub(t, quota(CallSource.none), api);
      await t.ensureVisible(find.byKey(const ValueKey('hub-paid-quick-match')));
      await t.tap(find.byKey(const ValueKey('hub-paid-quick-match')));
      await t.pumpAndSettle();
      expect(find.text('Thanh toán 45.000₫'), findsOneWidget);
      expect(find.textContaining('tiền được hoàn tự động'), findsOneWidget);
      await fillSheet(t);
      await t.pumpAndSettle();
      expect(find.text('Dược sĩ đang trực'), findsOneWidget);
      expect(api.calls, isNot(contains('create')));
      await t.pumpWidget(const SizedBox());
    });
  });
}
