import 'dart:async';
import 'dart:convert';
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/consultation_checkout_api.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/consultation_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/booking_api.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/consultation_eligibility.dart';

class HubEligibility implements ConsultationEligibilityReader {
  ConsultationCoverage value = ConsultationCoverage.covered(
    'OWN',
    'GOLD',
    DateTime.utc(2027),
  );
  Completer<ConsultationCoverage>? held;
  int reads = 0;
  @override
  Future<ConsultationCoverage> read() async {
    reads++;
    return held == null ? value : held!.future;
  }
}

class HubBookings implements BookingRepository {
  BookingList value = BookingList([], DateTime.utc(2026, 10, 12));
  Completer<BookingList>? held;
  bool fail = false;
  int reads = 0;
  @override
  Future<BookingList> list({
    BookingStatus? status,
    String sort = 'startsAt',
  }) async {
    reads++;
    if (fail) throw StateError('isolated booking read failure');
    return held == null ? value : held!.future;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// DFOI-308: cổng thanh toán giả — checkout xong là PAID kèm [sessionId] ở lần hỏi đầu tiên.
ConsultationCheckoutApi paidCheckout(String sessionId) => ConsultationCheckoutApi(
      client: MockClient((req) async {
        const headers = {'content-type': 'application/json; charset=utf-8'};
        if (req.url.path == '/api/v1/consultations/checkout') {
          return http.Response(
              jsonEncode({
                'code': 0,
                'message': 'OK',
                'data': {
                  'paymentId': 'pay-1', 'reference': 'DFOI9', 'amount': 45000,
                  'fee': {'tier': 1, 'multiplier': 1.0, 'feeVnd': 45000},
                  'holdExpiresAt': null, 'gateway': 'VNPAY', 'checkoutUrl': '', 'qrCode': null,
                },
              }),
              201,
              headers: headers);
        }
        return http.Response(jsonEncode({'paymentId': 'pay-1', 'status': 'PAID', 'sessionId': sessionId}), 200,
            headers: headers);
      }),
      baseUrl: Uri.parse('https://be.test'),
      identity: () => const ConsultationIdentity('u1', 'tok'),
    );

/// Từ màn thanh toán: bấm trả, chờ nhịp hỏi đầu tiên (3 s), rồi màn tự đóng với phiên đã tạo.
Future<void> payThrough(WidgetTester tester) async {
  await tester.ensureVisible(find.text('Thanh toán 45.000₫'));
  await tester.pump();
  await tester.tap(find.text('Thanh toán 45.000₫'));
  await tester.pump();
  await tester.pump();
  await tester.pump(const Duration(seconds: 3));
  await tester.pumpAndSettle();
}
