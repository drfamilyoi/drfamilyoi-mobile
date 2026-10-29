import 'dart:convert';

import 'package:drfamilyoi_mobile_pharmacist/features/consultation/booking_api.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/consultation_checkout_api.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/consultation_eligibility.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/consultation_models.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/consultation_repository.dart';
import 'package:drfamilyoi_mobile_pharmacist/screens/consultation/booking_views.dart';
import 'package:drfamilyoi_mobile_pharmacist/screens/consultation/consultation_payment_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'booking_test.dart' as b;
import 'consultation_test.dart' as f;
import 'dfoi_297_test.dart' as hub;
import 'hub_fakes.dart' show HubEligibility;

const _fee = ConsultationFee(tier: 3, multiplier: 2, feeVnd: 60000);
const _json = {'content-type': 'application/json; charset=utf-8'};

Map<String, dynamic> _checkoutData({String? hold}) => {
      'paymentId': 'pay-1', 'reference': 'DFOI9', 'amount': 60000,
      'fee': {'tier': 3, 'multiplier': 2.0, 'feeVnd': 60000},
      'holdExpiresAt': hold, 'gateway': 'VNPAY', 'checkoutUrl': 'https://gw.test/pay', 'qrCode': null,
    };

/// GET /payments/pay-1 answers [statuses] in order, then repeats the last one; POST …/cancel answers [cancelled].
(ConsultationCheckoutApi, List<http.Request>) _api(
    {int checkoutStatus = 201,
    Map<String, dynamic>? checkoutBody,
    List<Map<String, dynamic>> statuses = const [{'status': 'PENDING'}],
    Map<String, dynamic> cancelled = const {'status': 'CANCELLED'}}) {
  final sent = <http.Request>[];
  var i = 0;
  final client = MockClient((req) async {
    sent.add(req);
    if (req.url.path == '/api/v1/consultations/checkout') {
      return http.Response(jsonEncode(checkoutBody ?? {'code': 0, 'message': 'OK', 'data': _checkoutData()}),
          checkoutStatus, headers: _json);
    }
    if (req.url.path == '/payments/pay-1/cancel') {
      return http.Response(jsonEncode({'paymentId': 'pay-1', ...cancelled}), 200, headers: _json);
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
Future<List<Object?>> _open(WidgetTester tester, Widget view) async {
  GoogleFonts.config.allowRuntimeFetching = false;
  final popped = <Object?>[];
  await tester.pumpWidget(MaterialApp(
      home: Builder(
          builder: (context) => TextButton(
              onPressed: () async => popped.add(await Navigator.of(context).push(MaterialPageRoute(builder: (_) => view))),
              child: const Text('open')))));
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
  return popped;
}

/// The waiting state spins forever, so never pumpAndSettle while waiting.
Future<void> _tick(WidgetTester tester, [int times = 6]) async {
  for (var i = 0; i < times; i++) {
    await tester.pump(const Duration(milliseconds: 20));
  }
}

ConsultationPaymentView _view(ConsultationCheckoutApi api, List<Uri> opened, {String? startsAt, String? slotLabel}) =>
    ConsultationPaymentView(
      api: api,
      pharmacistId: 'd1',
      pharmacistName: 'DS Lan',
      fee: _fee,
      topic: 'Liều Insulin',
      startsAt: startsAt,
      slotLabel: slotLabel,
      poll: const Duration(milliseconds: 10),
      openUrl: (u) async {
        opened.add(u);
        return true;
      },
    );

void main() {
  test('checkout gửi dược sĩ, nội dung và cổng — không bao giờ gửi số tiền', () async {
    final (api, sent) = _api();
    final c = await api.checkout(
        pharmacistId: 'd1', topic: 'Liều', note: null, startsAt: '2026-10-30T02:00:00Z', gateway: 'MOMO');
    expect(jsonDecode(sent.single.body),
        {'pharmacistId': 'd1', 'topic': 'Liều', 'requestNote': null, 'startsAt': '2026-10-30T02:00:00Z', 'gateway': 'MOMO'});
    expect(sent.single.headers['Authorization'], 'Bearer tok');
    expect((c.paymentId, c.fee.feeVnd, c.checkoutUrl, c.holdExpiresAt), ('pay-1', 60000, 'https://gw.test/pay', null));
  });

  test('409/4101 thành ConsultationFailure 4101', () async {
    final (api, _) = _api(checkoutStatus: 409, checkoutBody: {'code': 4101, 'message': 'slot taken', 'data': null});
    await expectLater(api.checkout(pharmacistId: 'd1', topic: 'x', gateway: 'VNPAY'),
        throwsA(isA<ConsultationFailure>().having((e) => e.code, 'code', 4101)));
  });

  test('lý do hoàn tiền giống hệt câu của máy chủ', () {
    expect(refundReasonText('PHARMACIST_UNAVAILABLE'), 'Dược sĩ không còn nhận tư vấn.');
    expect(refundReasonText('SLOT_TAKEN'), 'Khung giờ đã có người đặt.');
    expect(refundReasonText('???'), 'Không tạo được yêu cầu.');
  });

  test('khung giờ và danh bạ đọc phí', () {
    final slots = BookingSlots.fromJson({
      'slotMinutes': 30, 'days': [], 'serverNow': '2026-10-28T03:00:00Z',
      'fee': {'tier': 2, 'multiplier': 1.5, 'feeVnd': 45000},
    });
    expect((slots.fee!.feeVnd, slots.fee!.times), (45000, '×1.5'));
    final p = ConsultationPharmacist.fromJson({
      'id': 'd1', 'name': 'DS', 'specialties': [], 'rating': 0, 'ratingCount': 0, 'onDuty': true,
      'fee': {'tier': 1, 'multiplier': 1.0, 'feeVnd': 30000},
    });
    expect((p.fee!.tier, p.fee!.feeVnd, p.fee!.times), (1, 30000, '×1'));
  });

  testWidgets('hiện giá, hạng và nút thanh toán', (tester) async {
    final (api, _) = _api();
    await _open(tester, _view(api, []));
    expect(find.text('60.000₫'), findsOneWidget);
    expect(find.text('Hạng 3 · ×2'), findsOneWidget);
    expect(find.text('Thanh toán 60.000₫'), findsOneWidget);
  });

  testWidgets('trả xong: mở cổng, chờ, PAID kèm phiên thì đóng màn với id phiên', (tester) async {
    final opened = <Uri>[];
    final (api, _) = _api(statuses: [{'status': 'PENDING'}, {'status': 'PAID', 'sessionId': 's1'}]);
    final popped = await _open(tester, _view(api, opened));
    await tester.tap(find.text('Thanh toán 60.000₫'));
    await _tick(tester);
    expect(opened.single, Uri.parse('https://gw.test/pay'));
    await _tick(tester, 10);
    await tester.pumpAndSettle();
    expect(popped.single, isA<ConsultationPaid>().having((p) => p.sessionId, 'sessionId', 's1'));
  });

  testWidgets('đặt lịch: giữ chỗ tới giờ máy chủ báo, PAID kèm lịch thì trả id lịch', (tester) async {
    final (api, _) = _api(
      checkoutBody: {'code': 0, 'message': 'OK', 'data': _checkoutData(hold: '2026-10-30T01:05:00Z')},
      statuses: [{'status': 'PENDING'}, {'status': 'PENDING'}, {'status': 'PAID', 'bookingId': 'b1'}],
    );
    final popped = await _open(tester, _view(api, [], startsAt: '2026-10-30T02:00:00Z', slotLabel: '09:00 30/10'));
    expect(find.textContaining('09:00 30/10'), findsOneWidget);
    await tester.tap(find.text('Thanh toán 60.000₫'));
    await _tick(tester, 2);
    expect(find.text('Giữ chỗ đến 08:05'), findsOneWidget); // 01:05Z = 08:05 giờ VN
    await _tick(tester, 10);
    await tester.pumpAndSettle();
    expect(popped.single, isA<ConsultationPaid>().having((p) => p.bookingId, 'bookingId', 'b1'));
  });

  testWidgets('trả xong nhưng dược sĩ vừa ngừng nhận: báo hoàn tự động', (tester) async {
    final (api, _) = _api(statuses: [{'status': 'REFUND_PENDING', 'refundReason': 'PHARMACIST_UNAVAILABLE'}]);
    await _open(tester, _view(api, []));
    await tester.tap(find.text('Thanh toán 60.000₫'));
    await _tick(tester, 10);
    expect(find.textContaining('Dược sĩ không còn nhận tư vấn'), findsOneWidget);
    expect(find.textContaining('hoàn tự động'), findsOneWidget);
  });

  testWidgets('cổng huỷ: "Thử lại" quay về nút thanh toán', (tester) async {
    final (api, _) = _api(statuses: [{'status': 'CANCELLED'}]);
    await _open(tester, _view(api, []));
    await tester.tap(find.text('Thanh toán 60.000₫'));
    await _tick(tester, 10);
    expect(find.text('Thanh toán không thành công'), findsOneWidget);
    await tester.tap(find.text('Thử lại'));
    await tester.pumpAndSettle();
    expect(find.text('Thanh toán 60.000₫'), findsOneWidget);
  });

  testWidgets('cổng chưa cấu hình (4201): báo và ở lại màn', (tester) async {
    final (api, _) = _api(checkoutStatus: 503, checkoutBody: {'code': 4201, 'message': 'gateway not available', 'data': null});
    await _open(tester, _view(api, []));
    await tester.tap(find.text('Thanh toán 60.000₫'));
    await tester.pumpAndSettle();
    expect(find.text('Cổng thanh toán này tạm chưa dùng được. Hãy chọn cổng khác.'), findsOneWidget);
    expect(find.text('Thanh toán 60.000₫'), findsOneWidget);
  });

  testWidgets('đặt lịch gặp 4102: câu của lịch hẹn', (tester) async {
    final (api, _) = _api(checkoutStatus: 409, checkoutBody: {'code': 4102, 'message': 'x', 'data': null});
    await _open(tester, _view(api, [], startsAt: '2026-10-30T02:00:00Z', slotLabel: '09:00 30/10'));
    await tester.tap(find.text('Thanh toán 60.000₫'));
    await tester.pumpAndSettle();
    expect(find.text('Bạn đang có 3 lịch hẹn chờ hoặc đã xác nhận.'), findsOneWidget);
  });

  testWidgets('4009: câu dành cho bệnh nhân', (tester) async {
    final (api, _) = _api(checkoutStatus: 403, checkoutBody: {'code': 4009, 'message': 'x', 'data': null});
    await _open(tester, _view(api, []));
    await tester.tap(find.text('Thanh toán 60.000₫'));
    await tester.pumpAndSettle();
    expect(find.text('Dược sĩ này hiện chưa nhận tư vấn. Hãy chọn dược sĩ khác.'), findsOneWidget);
  });

  testWidgets('4101: "Chọn khung giờ khác" đóng màn với null', (tester) async {
    final (api, _) = _api(checkoutStatus: 409, checkoutBody: {'code': 4101, 'message': 'x', 'data': null});
    final popped = await _open(tester, _view(api, [], startsAt: '2026-10-30T02:00:00Z', slotLabel: '09:00 30/10'));
    await tester.tap(find.text('Thanh toán 60.000₫'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Chọn khung giờ khác'));
    await tester.pumpAndSettle();
    expect(popped, [null]);
  });

  testWidgets('quay lại app từ trình duyệt: hỏi trạng thái ngay', (tester) async {
    final (api, sent) = _api(); // PENDING mãi
    await _open(tester, _view(api, []));
    await tester.tap(find.text('Thanh toán 60.000₫'));
    await _tick(tester, 2);
    final before = sent.where((r) => r.method == 'GET').length;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    expect(sent.where((r) => r.method == 'GET').length, greaterThan(before));
  });

  testWidgets('trạng thái lạ: vẫn chờ, không báo thất bại', (tester) async {
    final (api, _) = _api(statuses: [{'status': 'WHATEVER'}]);
    await _open(tester, _view(api, []));
    await tester.tap(find.text('Thanh toán 60.000₫'));
    await _tick(tester, 10);
    expect(find.text('Đang chờ cổng thanh toán xác nhận'), findsOneWidget);
  });

  testWidgets('mở cổng thất bại: báo và còn nút mở lại', (tester) async {
    final (api, _) = _api();
    await _open(
        tester,
        ConsultationPaymentView(
            api: api, pharmacistId: 'd1', pharmacistName: 'DS', fee: _fee, topic: 'x',
            poll: const Duration(milliseconds: 10), openUrl: (_) async => false));
    await tester.tap(find.text('Thanh toán 60.000₫'));
    await _tick(tester, 3);
    expect(find.textContaining('Không mở được trang thanh toán'), findsOneWidget);
    expect(find.text('Mở lại trang thanh toán'), findsOneWidget);
  });

  testWidgets('back hệ thống khi đang chờ: hỏi lại, huỷ ở BE, nhịp PAID muộn không pop thêm', (tester) async {
    final (api, sent) =
        _api(statuses: [for (var i = 0; i < 40; i++) {'status': 'PENDING'}, {'status': 'PAID', 'sessionId': 's1'}]);
    final popped = await _open(tester, _view(api, []));
    await tester.tap(find.text('Thanh toán 60.000₫'));
    await _tick(tester, 2);
    await tester.binding.handlePopRoute();
    await _tick(tester);
    expect(find.text('Huỷ thanh toán?'), findsOneWidget);
    expect(popped, isEmpty);
    await tester.tap(find.text('Huỷ thanh toán'));
    await tester.pumpAndSettle();
    expect(find.text('open'), findsOneWidget);
    expect(sent.where((r) => r.method == 'POST' && r.url.path == '/payments/pay-1/cancel'), hasLength(1));
    await tester.pump(const Duration(milliseconds: 100));
    expect(popped, [null]);
    expect(find.text('open'), findsOneWidget);
  });

  testWidgets('PAID tới khi hộp thoại huỷ đang mở: đóng hộp thoại, đi tiếp như đã trả', (tester) async {
    final (api, sent) = _api(statuses: [{'status': 'PENDING'}, {'status': 'PENDING'}, {'status': 'PAID', 'sessionId': 's1'}]);
    final popped = await _open(tester, _view(api, []));
    await tester.tap(find.text('Thanh toán 60.000₫'));
    await _tick(tester, 1);
    await tester.binding.handlePopRoute();
    await _tick(tester, 10);
    await tester.pumpAndSettle();
    expect(find.text('Huỷ thanh toán?'), findsNothing);
    expect(popped.single, isA<ConsultationPaid>().having((p) => p.sessionId, 'sessionId', 's1'));
    expect(sent.where((r) => r.url.path.endsWith('/cancel')), isEmpty);
  });

  testWidgets('"Tiếp tục chờ" ở lại màn và không huỷ', (tester) async {
    final (api, sent) = _api();
    final popped = await _open(tester, _view(api, []));
    await tester.tap(find.text('Thanh toán 60.000₫'));
    await _tick(tester, 2);
    await tester.ensureVisible(find.text('Huỷ'));
    await tester.tap(find.text('Huỷ'));
    await _tick(tester);
    await tester.tap(find.text('Tiếp tục chờ'));
    await _tick(tester);
    expect(find.text('Đang chờ cổng thanh toán xác nhận'), findsOneWidget);
    expect(popped, isEmpty);
    expect(sent.where((r) => r.url.path.endsWith('/cancel')), isEmpty);
  });

  testWidgets('huỷ khi cổng vừa báo đã trả: đi tiếp như đã trả', (tester) async {
    final (api, _) = _api(cancelled: {'status': 'PAID', 'bookingId': 'b1'});
    final popped = await _open(tester, _view(api, [], startsAt: '2026-10-30T02:00:00Z', slotLabel: '09:00 30/10'));
    await tester.tap(find.text('Thanh toán 60.000₫'));
    await _tick(tester, 2);
    await tester.ensureVisible(find.text('Huỷ'));
    await tester.tap(find.text('Huỷ'));
    await _tick(tester);
    expect(find.textContaining('Khung giờ đang giữ sẽ được nhả'), findsOneWidget);
    await tester.tap(find.text('Huỷ thanh toán'));
    await tester.pumpAndSettle();
    expect(popped.single, isA<ConsultationPaid>().having((p) => p.bookingId, 'bookingId', 'b1'));
  });

  test('không còn ai bị chặn vì gói (D3)', () async {
    expect((await const PaidPerSessionEligibility().read()).state, CoverageState.covered);
  });

  testWidgets('S55 shows the fee and goes to the pay screen instead of create()', (tester) async {
    GoogleFonts.config.allowRuntimeFetching = false;
    final repo = b.FakeBookings()..fee = _fee;
    const startsAt = '2026-10-16T09:00:00.000+07:00';
    await tester.pumpWidget(b.app('s55', const BookingPharmacist(f.pharmacist, 'DS Hoàng Mai'),
        S55BookingForm(repository: repo, eligibility: HubEligibility())));
    await tester.pumpAndSettle();
    expect(find.textContaining('Phí tư vấn: 60.000₫'), findsOneWidget);
    expect(find.text('Gold'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('day-2026-10-16')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('slot-$startsAt')));
    await tester.enterText(find.byType(TextField).first, 'Liều Insulin');
    await tester.ensureVisible(find.text('Thanh toán 60.000₫'));
    await tester.tap(find.text('Thanh toán 60.000₫'));
    await tester.pumpAndSettle();
    final view = tester.widget<ConsultationPaymentView>(find.byType(ConsultationPaymentView));
    expect((view.startsAt, view.fee.feeVnd), (startsAt, 60000));
    expect(repo.created, isEmpty); // the old create endpoint is never called
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('S31 shows the fee and the request sheet goes to the pay screen', (tester) async {
    GoogleFonts.config.allowRuntimeFetching = false;
    tester.view.physicalSize = const Size(360, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final repo = _FeeDirectory();
    await hub.start(tester, repo);
    expect(find.text('45.000₫ / phiên · Hạng 1'), findsOneWidget);
    await hub.tap(tester, find.byKey(const ValueKey('message-${f.pharmacist}')));
    await tester.enterText(find.byType(TextField).first, 'Tương tác thuốc');
    await hub.tap(tester, find.text('Tiếp tục thanh toán · 45.000₫'));
    expect(find.byType(ConsultationPaymentView), findsOneWidget);
    expect(repo.creates, 0);
    await hub.stop(tester);
  });
}

class _FeeDirectory extends hub.HubRepository {
  @override
  Future<ConsultationPage<ConsultationPharmacist>> directory({String? afterId}) async => ConsultationPage(
        [
          ConsultationPharmacist(
            id: f.pharmacist,
            name: 'DS Test',
            specialties: ['Dược lâm sàng'],
            rating: 4.5,
            ratingCount: 2,
            onDuty: true,
            fee: const ConsultationFee(tier: 1, multiplier: 1, feeVnd: 45000),
          ),
        ],
        null,
        f.now,
      );
}
