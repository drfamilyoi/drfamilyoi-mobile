import 'package:drfamilyoi_mobile_pharmacist/features/auth/push_notification_service.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/consultation_routing.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/payments/consultation_history_api.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/payments/invoice_pdf.dart';
import 'package:drfamilyoi_mobile_pharmacist/screens/payments/consultation_history_views.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

Map<String, dynamic> historyJson(String id, String money,
        {String paidAt = '2026-10-14T03:00:00Z', String? sessionStatus = 'COMPLETED', String? complaint}) =>
    {
      'paymentId': id, 'paidAt': paidAt,
      'counterpart': {'id': 'd1', 'name': 'DS Nguyễn Văn D', 'avatarUrl': null},
      'tier': 3, 'multiplier': 2.0, 'feeVnd': 60000, 'amountPaidVnd': 60000, 'gateway': 'VNPAY',
      'channels': ['CHAT', 'VOICE'], 'startedAt': '2026-10-14T03:01:00Z', 'endedAt': '2026-10-14T03:21:00Z',
      'durationSeconds': 1200, 'sessionId': 's-$id', 'bookingId': null, 'sessionStatus': sessionStatus,
      'bookingStatus': null, 'moneyStatus': money, 'refundReason': complaint == null ? null : 'COMPLAINT',
      'refundedAt': null, 'complaintReference': complaint, 'invoiceId': null, 'invoiceReference': null,
    };

class FakeHistoryApi extends HistoryApi {
  final List<Map<String, dynamic>> items;
  final Map<String, dynamic>? detail;
  final Map<String, dynamic> totalsJson;
  final calls = <String>[];
  FakeHistoryApi(this.items, {this.detail, this.totalsJson = const {'spentVnd': 120000, 'refundedVnd': 180000}});

  @override
  Future<HistoryPage> list(String role, {String filter = 'ALL', DateTime? month, String? before, int limit = 20}) async {
    calls.add('$role:$filter:${before ?? ''}');
    return HistoryPage.fromJson({'items': items, 'nextBefore': before == null && items.length > 1 ? 'cursor' : null});
  }

  @override
  Future<HistoryTotals> totals(String role, DateTime month) async => HistoryTotals.fromJson(totalsJson);

  @override
  Future<HistoryDetail?> item(String paymentId) async => detail == null ? null : HistoryDetail.fromJson(detail!);
}

Map<String, dynamic> _detail(Map<String, dynamic> base, {Map<String, dynamic>? refund, bool canRate = false}) => {
      ...base,
      'role': 'PATIENT',
      'breakdown': {
        'baseFeeVnd': 30000, 'multiplier': 2.0, 'feeVnd': 60000,
        'paid': {'at': '2026-10-13T03:00:00Z', 'gateway': 'VNPAY', 'gatewayRef': 'VNP123'},
        'refund': ?refund,
        'finalPaidVnd': refund == null ? 60000 : 0,
      },
      'invoice': null,
      'canRate': canRate,
    };

Future<void> _pump(WidgetTester tester, Widget w) async {
  GoogleFonts.config.allowRuntimeFetching = false;
  await tester.pumpWidget(MaterialApp(home: w, onGenerateRoute: (s) => MaterialPageRoute(builder: (_) => const Scaffold())));
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('nhãn trạng thái tiền (BR-new-19) và chip thẻ', () {
    expect([for (final s in MoneyStatus.values) moneyStatusLabel(s)], [
      'Đã thanh toán – chờ tư vấn', 'Đã thanh toán', 'Đang hoàn tiền', 'Đã hoàn tiền', 'Hoàn tiền theo khiếu nại',
      'Hoàn cho bệnh nhân theo khiếu nại',
    ]);
    HistoryItem it(String m, [String? s = 'COMPLETED']) => HistoryItem.fromJson(historyJson('x', m, sessionStatus: s));
    expect(it('SETTLED').patientChip, 'Hoàn thành');
    expect(it('HELD', 'ACTIVE').patientChip, 'Đang diễn ra');
    expect(it('HELD', null).patientChip, 'Chờ dược sĩ');
    expect(it('REFUNDED_COMPLAINT').patientChip, 'Hoàn tiền theo khiếu nại');
    expect(it('REVERSED').pharmacistChip, 'Đã đảo theo khiếu nại');
    expect(it('REFUNDED').pharmacistChip, 'Hoàn cho bệnh nhân');
  });

  testWidgets('S54: tổng tháng, giá đã hoàn bị gạch, lọc và tải thêm', (tester) async {
    final api = FakeHistoryApi([historyJson('p1', 'SETTLED'), historyJson('p2', 'REFUNDED', sessionStatus: 'EXPIRED')]);
    await _pump(tester, S54ConsultationHistory(api: api, now: () => DateTime.utc(2026, 10, 20)));
    expect(find.text('120.000₫'), findsOneWidget);
    expect(find.text('180.000₫'), findsOneWidget);
    final struck = tester.widgetList<Text>(find.text('60.000₫')).where((t) => t.style?.decoration == TextDecoration.lineThrough);
    expect(struck.length, 1);
    expect(find.text('ĐÃ HOÀN TIỀN'), findsOneWidget); // Tag viết hoa
    await tester.tap(find.text('Tải thêm'));
    await tester.pumpAndSettle();
    expect(api.calls, contains('PATIENT:ALL:cursor'));
    await tester.tap(find.text('Hoàn tiền'));
    await tester.pumpAndSettle();
    expect(api.calls.last, 'PATIENT:REFUNDED:');
  });

  testWidgets('S54: tháng trống', (tester) async {
    await _pump(tester, S54ConsultationHistory(api: FakeHistoryApi(const []), now: () => DateTime.utc(2026, 10, 20)));
    expect(find.text('Chưa có phiên tư vấn nào trong tháng này.'), findsOneWidget);
  });

  testWidgets('S58: bảng tính, hoàn theo khiếu nại, không cho báo cáo lại', (tester) async {
    final base = historyJson('p4', 'REFUNDED_COMPLAINT', complaint: 'KN000003');
    await _pump(tester, S58ConsultationReceipt(paymentId: 'p4', api: FakeHistoryApi(const [], detail: _detail(base,
        refund: {'at': '2026-10-20T03:00:00Z', 'destination': 'VNPAY', 'reason': 'COMPLAINT',
          'complaintReference': 'KN000003', 'done': true}))));
    expect(find.text('30.000₫ × 2 = 60.000₫'), findsOneWidget);
    expect(find.textContaining('Khiếu nại KN000003'), findsOneWidget);
    expect(find.text('0₫'), findsOneWidget); // thực trả
    expect(find.text('Đánh giá dược sĩ'), findsNothing);
    expect(find.text('Báo cáo sự cố'), findsNothing);
  });

  testWidgets('S58: phiên đã chốt thì đánh giá và báo cáo được', (tester) async {
    await _pump(tester, S58ConsultationReceipt(paymentId: 'p1',
        api: FakeHistoryApi(const [], detail: _detail(historyJson('p1', 'SETTLED'), canRate: true))));
    expect(find.text('Đánh giá dược sĩ'), findsOneWidget);
    expect(find.text('Báo cáo sự cố'), findsOneWidget);
    expect(find.text('Đặt lại'), findsOneWidget);
  });

  testWidgets('S58: không phải của mình thì không tìm thấy', (tester) async {
    await _pump(tester, S58ConsultationReceipt(paymentId: 'x', api: FakeHistoryApi(const [])));
    expect(find.text('Không tìm thấy phiên này.'), findsOneWidget);
  });

  test('PDF biên nhận dựng được cả hai bản, có tiếng Việt', () async {
    final invoice = {
      'reference': 'HD000001', 'issued_at': '2026-10-10T03:20:00Z',
      'details': {
        'topic': 'Huyết áp', 'patientName': 'Bệnh nhân Hoá', 'pharmacistName': 'DS Nguyễn Văn D', 'channels': ['CHAT'],
        'startedAt': '2026-10-10T03:00:00Z', 'endedAt': '2026-10-10T03:20:00Z', 'tier': 3, 'multiplier': 2.0,
        'baseFeeVnd': 30000, 'feeVnd': 60000, 'amountPaidVnd': 60000, 'gateway': 'VNPAY', 'gatewayRef': 'VNP1',
        'paidAt': '2026-10-10T02:59:00Z', 'commissionRate': 0.3, 'commissionVnd': 18000, 'netVnd': 42000,
      },
    };
    for (final copy in [false, true]) {
      final bytes = await buildInvoicePdf(invoice, pharmacistCopy: copy);
      expect(String.fromCharCodes(bytes.take(5)), '%PDF-');
    }
  });

  test('push hoàn tiền / hoá đơn mở biên nhận của đúng vai', () {
    expect(serverPushPayload({'type': 'INVOICE_ISSUED', 'paymentId': 'p1', 'role': 'PATIENT'}), 'INVOICE_ISSUED:p1:PATIENT');
    expect(isServerPushPayload('PAYMENT_REFUNDED:p1:PATIENT'), isTrue);
    expect(paymentPushDestination('PAYMENT_REFUNDED:p1:PATIENT'), (pharmacist: false, route: 's58', bookingId: 'p1'));
    expect(paymentPushDestination('INVOICE_ISSUED:p1:PHARMACIST'), (pharmacist: true, route: 'p52', bookingId: 'p1'));
    expect(paymentPushDestination('INVOICE_ISSUED::PATIENT'), isNull);
  });

  test('DFOI-331: đã trả yêu cầu tức thì mở đúng yêu cầu, lịch hẹn mở S51, bỏ dở mở S31', () {
    const pay = '0b9e8c1d-6a4f-4f0e-8d3b-5c2a1e7f9d40', session = '6f1c0a52-3c1e-4d55-9a7e-2b5f4f0d9a11';
    final instant = serverPushPayload({'type': consultationPaidPush, 'paymentId': pay, 'sessionId': session});
    final booking = serverPushPayload({'type': consultationPaidPush, 'paymentId': pay, 'bookingId': 'b1'});
    final expired = serverPushPayload({'type': consultationPaymentExpiredPush, 'paymentId': pay});
    expect(instant, 'CONSULTATION_PAID:$pay:$session:');
    expect(booking, 'CONSULTATION_PAID:$pay::b1');
    for (final p in [instant, booking, expired]) {
      expect(isServerPushPayload(p), isTrue);
      expect(paymentPushDestination(p), isNull);
      expect(bookingPushDestination(p), isNull);
    }
    // Tức thì: không phải tuyến tên — đi qua consultationRouter như một push CONSULTATION_STATE của bệnh nhân.
    expect(consultationPaymentPushDestination(instant), isNull);
    final push = ConsultationPush.parse(paidConsultationPush(pay, session))!;
    expect((push.sessionId, push.eventId, push.role), (session, pay, ConsultationRole.patient));
    expect(consultationPaymentPushDestination(booking), (pharmacist: false, route: 's51', bookingId: null));
    expect(consultationPaymentPushDestination(expired), (pharmacist: false, route: 's31', bookingId: null));
    expect(consultationPaymentPushDestination('CONSULTATION_PAID:::'), (pharmacist: false, route: 's31', bookingId: null));
    expect(consultationPaymentPushDestination('PAYMENT_REFUNDED:p1:PATIENT'), isNull);
  });
}
