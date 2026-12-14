import 'dart:async';
import 'dart:convert';

import 'package:drfamilyoi_mobile_pharmacist/features/subscription/subscription_api.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/subscription/subscription_screens.dart';
import 'package:drfamilyoi_mobile_pharmacist/prototype/design.dart' show T;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';

http.Response _json(Object body, [int status = 200]) =>
    http.Response.bytes(utf8.encode(jsonEncode(body)), status, headers: {'content-type': 'application/json'});

const _packages = [
  SubscriptionPackage(code: 'FREE', name: 'Miễn phí', priceVnd: 0, groupCapacity: 5, maxGroups: 1, includesConsultation: false, sort: 1),
  SubscriptionPackage(code: 'FAMILY', name: 'Gia đình', priceVnd: 199999, groupCapacity: 7, maxGroups: 3, includesConsultation: false, sort: 2),
  SubscriptionPackage(code: 'GOLD', name: 'Gold Health', priceVnd: 399999, groupCapacity: 7, maxGroups: 3, includesConsultation: false, sort: 3, sellable: false),
];

final _now = DateTime(2026, 10, 10, 9);

/// Không đụng Supabase hay mạng: mỗi lời gọi trả về đúng thứ test đặt.
class _FakeApi extends SubscriptionApi {
  _FakeApi({this.subs = const [], this.history = const [], this.statuses = const [], List<SubscriptionPackage>? packages})
      : packageList = packages ?? _packages,
        super(accessToken: () => 'tok');
  final List<SubscriptionPackage> packageList;
  List<Subscription> subs;
  final List<SubscriptionPayment> history;
  final List<PaymentState> statuses;
  final checkouts = <(String, String)>[];
  final periods = <PlanPeriod>[];
  int polled = 0;
  SubscriptionException? checkoutError;

  @override
  Future<List<SubscriptionPackage>> packages() async => packageList;
  @override
  Future<List<Subscription>> subscriptions() async => subs;
  @override
  Future<List<SubscriptionPayment>> payments({DateTime? month}) async => history;
  @override
  Future<CheckoutResult> checkout(String package, String gateway, {PlanPeriod period = PlanPeriod.monthly}) async {
    checkouts.add((package, gateway));
    periods.add(period);
    if (checkoutError != null) throw checkoutError!;
    return CheckoutResult('pay-1', 'DFOI42', package == 'GOLD' ? 399999 : 199999, 'https://gateway.test/pay',
        gateway == 'PAYOS' ? '00020101021238570010A000000727' : null);
  }

  CancelImpact impact = CancelImpact(packages: const ['Gold Health'], endsAt: DateTime(2026, 11, 1));
  final cancelled = <String?>[];
  SubscriptionException? cancelError;

  @override
  Future<CancelImpact> cancelPreview() async {
    if (cancelError != null) throw cancelError!;
    return impact;
  }

  @override
  Future<void> cancel(String? reason) async {
    cancelled.add(reason);
    subs = [for (final s in subs) s.cancelledAt == null && s.endsAt.isAfter(_now)
        ? Subscription(s.package, s.startsAt, s.endsAt, null, _now) : s];
  }

  final cancelledPayments = <String>[];
  PaymentState cancelResult = const PaymentState('CANCELLED');

  @override
  Future<PaymentState> cancelPayment(String paymentId) async {
    cancelledPayments.add(paymentId);
    if (cancelResult.status == 'CANCELLED') checkoutError = null; // thanh toán cũ đã đóng: máy chủ cho mở cái mới
    return cancelResult;
  }

  @override
  Future<PaymentState> status(String paymentId) async {
    final s = statuses[polled < statuses.length ? polled : statuses.length - 1];
    polled++;
    return s;
  }
}

/// DFOI-494: GET /payments/{id} that never answers (gateway hanging).
class _HangingStatus extends _FakeApi {
  _HangingStatus({super.history});
  int asked = 0;
  @override
  Future<PaymentState> status(String paymentId) {
    asked++;
    return Completer<PaymentState>().future;
  }
}

Future<void> _pump(WidgetTester tester, Widget screen, {Object? arg}) async {
  GoogleFonts.config.allowRuntimeFetching = false;
  await tester.pumpWidget(MaterialApp(
    onGenerateRoute: (s) => MaterialPageRoute(settings: RouteSettings(name: s.name, arguments: arg), builder: (_) => screen),
  ));
  await tester.pumpAndSettle();
}

Future<void> pumpS39(WidgetTester tester, SubscriptionApi api) => _pump(tester, S39(api: api, now: () => _now));

Future<void> pumpS38(WidgetTester tester, SubscriptionApi api, {Object? arg}) =>
    _pump(tester, S38(api: api, now: () => _now, openUrl: (_) async => true), arg: arg);

/// Màn dài hơn khung test 800x600: cuộn tới rồi mới bấm.
Future<void> _tap(WidgetTester tester, String text) async {
  await tester.ensureVisible(find.text(text));
  await tester.tap(find.text(text));
  await tester.pump();
}

Finder _banner(String name) => find.byWidgetPredicate(
      (widget) => widget is Image && widget.image is AssetImage &&
          (widget.image as AssetImage).assetName.startsWith('assets/images/subscription_$name.'),
    );

void main() {
  group('SubscriptionApi', () {
    test('checkout chỉ gửi gói và cổng — không bao giờ gửi số tiền', () async {
      late http.Request sent;
      final api = SubscriptionApi(
        client: MockClient((req) async {
          sent = req;
          return _json({
            'paymentId': 'p1', 'reference': 'DFOI7', 'package': 'GOLD', 'gateway': 'PAYOS',
            'amount': 2000, 'checkoutUrl': 'https://pay.payos.vn/x', 'qrCode': '0002',
          }, 201);
        }),
        baseUrl: 'https://be.test/',
        accessToken: () => 'tok',
      );
      final c = await api.checkout('GOLD', 'PAYOS');
      expect(sent.url.toString(), 'https://be.test/subscriptions/checkout');
      expect(sent.headers['Authorization'], 'Bearer tok');
      expect(jsonDecode(sent.body), {'package': 'GOLD', 'gateway': 'PAYOS', 'period': 'MONTHLY'});
      expect((c.reference, c.amount, c.qrCode), ('DFOI7', 2000, '0002'));
    });

    test('503 là cổng chưa mở, 502 là cổng lỗi, 401 là hết phiên', () async {
      for (final (code, message) in [
        (503, SubscriptionApi.gatewayOff),
        (502, SubscriptionApi.gatewayDown),
        (401, SubscriptionApi.expired),
        (500, SubscriptionApi.busy),
      ]) {
        final api = SubscriptionApi(
            client: MockClient((_) async => _json({'error': 'x'}, code)), baseUrl: 'https://be.test', accessToken: () => 'tok');
        await expectLater(api.checkout('GOLD', 'VNPAY'),
            throwsA(isA<SubscriptionException>().having((e) => e.message, 'message', message)));
      }
    });

    test('DFOI-398: 409 ở checkout là đang có giao dịch mở; huỷ gửi POST /payments/{id}/cancel', () async {
      final sent = <http.Request>[];
      final api = SubscriptionApi(
        client: MockClient((req) async {
          sent.add(req);
          return req.url.path == '/subscriptions/checkout'
              ? _json({'error': 'checkout in progress'}, 409)
              : _json({'paymentId': 'old-1', 'status': 'PAID', 'endsAt': '2026-11-10T02:00:00+00:00'});
        }),
        baseUrl: 'https://be.test',
        accessToken: () => 'tok',
      );
      await expectLater(api.checkout('FAMILY', 'VNPAY'),
          throwsA(isA<SubscriptionException>().having((e) => e.message, 'message', SubscriptionApi.checkoutOpen)));
      final s = await api.cancelPayment('old-1');
      expect((sent.last.method, sent.last.url.path), ('POST', '/payments/old-1/cancel'));
      expect(s.status, 'PAID');
    });

    test('status đọc hạn mới khi đã trả', () async {
      final api = SubscriptionApi(
        client: MockClient((req) async {
          expect(req.url.path, '/payments/pay-1');
          return _json({'status': 'PAID', 'endsAt': '2026-11-10T02:00:00+00:00'});
        }),
        baseUrl: 'https://be.test',
        accessToken: () => 'tok',
      );
      final s = await api.status('pay-1');
      expect(s.settled, isTrue);
      expect(s.endsAt, DateTime.utc(2026, 11, 10, 2).toLocal());
    });
  });

  group('quy tắc gói', () {
    test('gói cao nhất đang hiệu lực thắng; gia hạn sớm nối tiếp ngày hết hạn', () {
      final subs = [
        Subscription('FAMILY', DateTime(2026, 10, 1), DateTime(2026, 11, 1)),
        Subscription('GOLD', DateTime(2026, 10, 5), DateTime(2026, 11, 5)),
      ];
      expect(activeSubscription(subs, _packages, _now)!.package, 'GOLD');
      expect(activeSubscription(subs, _packages, DateTime(2026, 12, 1)), isNull);
      expect(nextPeriod('GOLD', subs, _now), (DateTime(2026, 11, 5), DateTime(2026, 12, 5)));
      expect(nextPeriod('FAMILY', const [], _now).$1, _now);
      expect(vnd(399999), '399.999₫');
      expect(vnd(2000), '2.000₫');
    });
  });

  group('huỷ gói (DFOI-295)', () {
    final gold = Subscription('GOLD', DateTime(2026, 10, 1), DateTime(2026, 11, 1));

    test('kỳ đã huỷ không còn hiệu lực và không được nối tiếp', () {
      final c = Subscription('GOLD', DateTime(2026, 10, 1), DateTime(2026, 11, 1), DateTime(2026, 10, 5));
      expect(c.activeAt(_now), isFalse);
      expect(activeSubscription([c], _packages, _now), isNull);
      expect(nextPeriod('GOLD', [c], _now).$1, _now);
    });

    test('dừng gia hạn vẫn giữ kỳ đang dùng và kỳ đã thanh toán trước', () {
      final end = DateTime(2026, 12, 1);
      final current = Subscription('GOLD', gold.startsAt, gold.endsAt, null, _now);
      final next = Subscription('GOLD', gold.endsAt, end, null, _now);
      expect(activeSubscription([current, next], _packages, _now), current);
      expect(paidThrough(current, [current, next]), end);
      expect(activeSubscription([current, next], _packages, end), isNull);
      expect(stopRenewalSummary(['Gold Health', 'Gold Health'], end),
          'Các kỳ đã thanh toán của gói Gold Health vẫn dùng được đến 01/12/2026.');
    });

    test('API huỷ: đường dẫn, thân rỗng, 409 và 400 chỉ áp cho đường huỷ', () async {
      final sent = <http.Request>[];
      SubscriptionApi api(int status, [Object body = const {}]) => SubscriptionApi(
          client: MockClient((req) async {
            sent.add(req);
            return _json(body, status);
          }),
          baseUrl: 'https://be.test',
          accessToken: () => 'tok');
      await api(200).cancel(null);
      expect((sent.last.method, sent.last.url.path), ('POST', '/subscriptions/cancel'));
      expect(jsonDecode(sent.last.body), {});
      final preview = await api(200, {
        'packages': ['Gold Health'],
        'endsAt': '2026-11-01T08:00:00Z',
      }).cancelPreview();
      expect(preview.endsAt?.toUtc(), DateTime.utc(2026, 11, 1, 8));
      expect((sent.last.method, sent.last.url.path), ('GET', '/subscriptions/cancel-preview'));
      Matcher msg(String m) => throwsA(isA<SubscriptionException>().having((e) => e.message, 'message', m));
      await expectLater(api(409).cancel(null), msg(SubscriptionApi.nothingToCancel));
      await expectLater(api(409).cancelPreview(), msg(SubscriptionApi.nothingToCancel));
      await expectLater(api(400).cancel('x'), msg(SubscriptionApi.reasonTooLong));
      // DFOI-398: 409 của checkout là nghĩa riêng của nó, không phải "không có gói để huỷ".
      await expectLater(api(409).checkout('GOLD', 'VNPAY'), msg(SubscriptionApi.checkoutOpen));
      // DFOI-385: 409 "gói thấp hơn gói đang dùng" có câu riêng.
      await expectLater(api(409, {'error': 'lower plan than active'}).checkout('FAMILY', 'VNPAY'), msg(SubscriptionApi.lowerPlan));
    });

    testWidgets('S39: gói Miễn phí không có nút huỷ', (tester) async {
      await _pump(tester, S39(api: _FakeApi(), now: () => _now));
      expect(find.text('Ghi nhận không mua thêm kỳ'), findsNothing);
    });

    testWidgets('S39: dừng gia hạn, giữ tên gói và quyền sử dụng đến hết hạn', (tester) async {
      final api = _FakeApi(subs: [gold]);
      await _pump(tester, S39(api: api, now: () => _now));
      await _tap(tester, 'Ghi nhận không mua thêm kỳ');
      await tester.pumpAndSettle();
      expect(find.textContaining('vẫn dùng được đến 01/11/2026'), findsOneWidget);
      await tester.enterText(find.byType(TextField), '  Đổi ý  ');
      await tester.tap(find.text('Xác nhận'));
      await tester.pumpAndSettle();
      expect(api.cancelled, ['Đổi ý']);
      expect(find.text('Đã ghi nhận hết hạn cuối kỳ'), findsOneWidget);
      expect(find.text('Gold Health'), findsWidgets);
      expect(find.text('Đang dùng gói miễn phí'), findsNothing);
      expect(find.text('Ghi nhận không mua thêm kỳ'), findsNothing);
    });

    testWidgets('S39: xem trước lỗi thì không mở hộp thoại, không huỷ gì', (tester) async {
      final api = _FakeApi(subs: [gold])..cancelError = const SubscriptionException(SubscriptionApi.nothingToCancel);
      await _pump(tester, S39(api: api, now: () => _now));
      await _tap(tester, 'Ghi nhận không mua thêm kỳ');
      await tester.pumpAndSettle();
      expect(find.text('Ghi nhận không mua thêm kỳ?'), findsNothing);
      expect(api.cancelled, isEmpty);
      expect(find.text('Ghi nhận không mua thêm kỳ'), findsOneWidget);
    });

    testWidgets('S39: bấm "Giữ gói" thì không huỷ', (tester) async {
      final api = _FakeApi(subs: [gold]);
      await _pump(tester, S39(api: api, now: () => _now));
      await _tap(tester, 'Ghi nhận không mua thêm kỳ');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Quay lại'));
      await tester.pumpAndSettle();
      expect(api.cancelled, isEmpty);
    });

    testWidgets('S39: lịch sử kỳ gói ghi "Đã huỷ"', (tester) async {
      final api = _FakeApi(subs: [Subscription('GOLD', DateTime(2026, 9, 1), DateTime(2026, 10, 1), DateTime(2026, 9, 9))]);
      await _pump(tester, S39(api: api, now: () => _now));
      expect(find.text('Đã huỷ 09/09/2026'), findsOneWidget);
    });
  });

  group('S39', () {
    // DFOI-398: Thịnh trả hai lần từ hai máy; DB có hai kỳ nối nhau, đầu màn chỉ hiện kỳ đầu.
    testWidgets('gia hạn trước: đầu màn hiện hạn của cả chuỗi kỳ, không chỉ kỳ hiện tại', (tester) async {
      final api = _FakeApi(packages: [_packages[0], _packages[1]], subs: [
        Subscription('FAMILY', DateTime(2026, 11, 10), DateTime(2027, 1, 10)), // .order(ends_at desc)
        Subscription('FAMILY', DateTime(2026, 10, 10), DateTime(2026, 11, 10)),
      ]);
      await _pump(tester, S39(api: api, now: () => _now));
      expect(find.text('Quyền lợi đến 10/01/2027'), findsOneWidget);
      expect(find.textContaining('Kỳ hiện tại tới 10/11/2026'), findsOneWidget);
      expect(find.text('còn 92 ngày'), findsOneWidget);
    });

    test('paidThrough chỉ nối kỳ cùng gói, chưa huỷ, liền nhau', () {
      final cur = Subscription('FAMILY', DateTime(2026, 10, 10), DateTime(2026, 11, 10));
      expect(paidThrough(cur, [cur]), DateTime(2026, 11, 10));
      expect(
          paidThrough(cur, [
            Subscription('FAMILY', DateTime(2026, 12, 10), DateTime(2027, 1, 10)), // thứ tự bất kỳ
            Subscription('FAMILY', DateTime(2026, 11, 10), DateTime(2026, 12, 10)),
            cur,
          ]),
          DateTime(2027, 1, 10));
      expect(
          paidThrough(cur, [
            cur,
            Subscription('GOLD', DateTime(2026, 11, 10), DateTime(2026, 12, 10)),
            Subscription('FAMILY', DateTime(2026, 11, 10), DateTime(2026, 12, 10), DateTime(2026, 10, 12)),
            Subscription('FAMILY', DateTime(2026, 11, 11), DateTime(2026, 12, 11)),
          ]),
          DateTime(2026, 11, 10),
          reason: 'khác gói, đã huỷ, hay có khoảng hở thì không nối');
    });

    testWidgets('người dùng Gold cũ: giữ Gold tới hết hạn, Gia đình (thấp hơn) chỉ mua được khi Gold hết hạn, lịch sử vẫn tên Gold', (tester) async {
      final api = _FakeApi(
        subs: [Subscription('GOLD', DateTime(2026, 10, 1), DateTime(2026, 11, 1))],
        history: [SubscriptionPayment('p41', 'GOLD', 'VNPAY', 399999, 'PAID', 'DFOI41', DateTime(2026, 10, 1))],
      );
      await _pump(tester, S39(api: api, now: () => _now));
      expect(find.text('Gold Health'), findsWidgets);
      expect(find.text('còn 22 ngày'), findsOneWidget);
      expect(_banner('gold'), findsOneWidget);
      expect(_banner('family'), findsOneWidget);
      expect(find.text('Miễn phí'), findsWidgets);
      expect(find.textContaining('/ tháng'), findsNothing, reason: 'S39 không ghi giá tháng, S38 mới chọn tháng/năm');
      expect(find.textContaining('Gia hạn Gold'), findsNothing);
      // DFOI-385: không mua gói thấp hơn khi gói cao hơn còn hiệu lực.
      expect(find.text('Mua Gia đình'), findsNothing);
      expect(find.text('Dùng được khi gói hiện tại hết hạn (01/11/2026)'), findsOneWidget);
      expect(find.text('Ghi nhận không mua thêm kỳ'), findsOneWidget);
      expect(find.textContaining('không còn bán; dùng tới hết hạn'), findsOneWidget);
      // Thanh toán gói đã chuyển sang tab "Gói cước" của S54; S39 chỉ còn lối đi tới đó.
      expect(find.textContaining('#DFOI41'), findsNothing);
      expect(find.byKey(const ValueKey('s39-payment-history')), findsOneWidget);
      expect(_banner('free'), findsOneWidget, reason: 'thẻ gói Miễn phí có banner riêng');
    });

    testWidgets('không có gói nào đang bán thì S38 báo rõ, không lỗi', (tester) async {
      final none = [_packages[0], const SubscriptionPackage(code: 'FAMILY', name: 'Gia đình', priceVnd: 199999, groupCapacity: 7, includesConsultation: false, sort: 2, sellable: false)];
      await pumpS38(tester, _FakeApi(packages: none));
      expect(find.text('Chưa có gói nào đang bán.'), findsOneWidget);
    });

    testWidgets('trả xong rồi đóng màn chờ: mở S39 thì hỏi lại thanh toán còn chờ', (tester) async {
      final api = _FakeApi(
        history: [SubscriptionPayment('p42', 'GOLD', 'VNPAY', 399999, 'PENDING', 'DFOI42', _now.subtract(const Duration(hours: 2)))],
        statuses: [PaymentState('PAID', DateTime(2026, 11, 10))],
      );
      await _pump(tester, S39(api: api, now: () => _now));
      expect(api.polled, 1, reason: 'BE hỏi cổng và kích hoạt nếu đã trả');
    });

    testWidgets('DFOI-494: cổng thanh toán treo thì màn vẫn hiện ngay, không chờ', (tester) async {
      final api = _HangingStatus(
        history: [SubscriptionPayment('p42', 'GOLD', 'VNPAY', 399000, 'PENDING', 'DFOI42', _now.subtract(const Duration(hours: 2)))],
      );
      GoogleFonts.config.allowRuntimeFetching = false;
      await tester.pumpWidget(MaterialApp(home: S39(api: api, now: () => _now)));
      await tester.pump();
      await tester.pump();
      expect(find.byKey(const ValueKey('s39-plan-name')), findsOneWidget, reason: 'không chờ BE / cổng');
      expect(api.asked, 1);
      // Hết 8 giây vẫn treo: bỏ, màn giữ nguyên.
      await tester.pump(const Duration(seconds: 9));
      expect(find.byKey(const ValueKey('s39-plan-name')), findsOneWidget);
    });

    testWidgets('chưa mua gì là Miễn phí', (tester) async {
      await _pump(tester, S39(api: _FakeApi(), now: () => _now));
      expect(find.text('Miễn phí'), findsWidgets);
      expect(find.text('Gói & thanh toán'), findsOneWidget);
      // Tên gói đứng đầu thẻ gói hiện tại; Miễn phí màu xám (DFOI-493).
      final name = tester.widget<Text>(find.byKey(const ValueKey('s39-plan-name')));
      expect((name.data, name.style?.color), ('Miễn phí', T.n600));
      expect(_banner('free'), findsOneWidget);
      expect(find.text('Chưa có giao dịch nào.'), findsNothing);
    });
  });

  test('DFOI-493: plan name colour follows the plan — free grey, family green, gold gold', () {
    expect(planNameColor(null), T.n600);
    expect(planNameColor('FREE'), T.n600);
    expect(planNameColor('FAMILY'), T.green);
    expect(planNameColor('GOLD'), T.warning);
  });

  test('DFOI-493: free-plan line sells the cheapest paid plan from live package data', () {
    const free = SubscriptionPackage(code: 'FREE', name: 'Miễn phí', priceVnd: 0, groupCapacity: 6, includesConsultation: false, sort: 1);
    const family = SubscriptionPackage(code: 'FAMILY', name: 'Gia đình là số 1', priceVnd: 179000, groupCapacity: 6,
        includesConsultation: false, sort: 2, monthlyCallQuota: 4, aiDailyLimit: 15);
    const gold = SubscriptionPackage(code: 'GOLD', name: 'Sức khỏe là Vàng', priceVnd: 399000, groupCapacity: 6,
        includesConsultation: false, sort: 3, monthlyCallQuota: 6, aiDailyLimit: 30);
    expect(freePlanUpsell([gold, free, family]),
        'Nâng cấp lên Gia đình là số 1 để có 4 lượt gọi dược sĩ mỗi tháng cho cả nhóm gia đình và '
        '15 tin nhắn trợ lý AI mỗi ngày, thay vì trả phí từng phiên tư vấn.');
    expect(freePlanUpsell([free]), isNull);
    expect(freePlanUpsell([free, family, gold])!.contains('nhóm gia đình để mở'), isFalse);
  });

  group('S38', () {
    testWidgets('màn thanh toán giữ bộ chọn kỳ và ẩn thẻ ngày gia hạn', (tester) async {
      final cancelled = Subscription(
        'FAMILY', DateTime(2026, 10, 1), DateTime(2026, 11, 1), DateTime(2026, 10, 5),
      );
      final api = _FakeApi(subs: [cancelled]);
      await pumpS38(tester, api, arg: 'FAMILY');

      expect(find.text('Thời hạn'), findsOneWidget);
      expect(find.text('1 tháng'), findsOneWidget);
      expect(find.text('Không tự gia hạn'), findsNothing);
      expect(find.textContaining('kỳ mới nối tiếp'), findsNothing);
      expect(find.text('Phương thức thanh toán'), findsOneWidget);
      expect(find.text('Thanh toán 199.999₫'), findsOneWidget);
    });

    testWidgets('trả xong ở cổng: mở trình duyệt, chờ, BE xác nhận thì báo kích hoạt', (tester) async {
      final opened = <Uri>[];
      final api = _FakeApi(statuses: [
        const PaymentState('PENDING'),
        PaymentState('PAID', DateTime(2026, 11, 10)),
      ]);
      await _pump(
          tester,
          S38(api: api, now: () => _now, poll: const Duration(seconds: 3), openUrl: (u) async {
            opened.add(u);
            return true;
          }),
          arg: 'FAMILY');
      expect(find.text('Thanh toán 199.999₫'), findsOneWidget);
      expect(find.text('MoMo'), findsNothing);
      await _tap(tester, 'Chuyển khoản VietQR');
      await _tap(tester, 'Thanh toán 199.999₫');
      expect(api.checkouts, [('FAMILY', 'PAYOS')]);
      expect(opened, [Uri.parse('https://gateway.test/pay')]);
      expect(find.text('Đang chờ xác nhận thanh toán…'), findsOneWidget);

      await tester.pump(const Duration(seconds: 3)); // PENDING
      expect(find.text('Đang chờ xác nhận thanh toán…'), findsOneWidget);
      await tester.pump(const Duration(seconds: 3)); // PAID
      await tester.pump();
      expect(find.text('Đã kích hoạt Gia đình'), findsOneWidget);
      expect(find.text('Thanh toán thành công. Hiệu lực đến 10/11/2026.'), findsOneWidget);
      await tester.pump(const Duration(seconds: 9));
      expect(api.polled, 2, reason: 'thôi hỏi khi đã có kết quả');
    });

    testWidgets('huỷ ở cổng thì báo không thành công, không kích hoạt', (tester) async {
      final api = _FakeApi(statuses: [const PaymentState('CANCELLED')]);
      await _pump(tester, S38(api: api, now: () => _now, openUrl: (_) async => true), arg: 'FAMILY');
      await _tap(tester, 'Thanh toán 199.999₫');
      await tester.pump(const Duration(seconds: 3));
      await tester.pump();
      expect(find.text('Thanh toán không thành công'), findsOneWidget);
      expect(api.checkouts, [('FAMILY', 'VNPAY')]);
      await _tap(tester, 'Thử lại');
      expect(find.text('Thanh toán 199.999₫'), findsOneWidget);
    });

    testWidgets('PayOS hiện mã VietQR ở màn chờ', (tester) async {
      final api = _FakeApi(statuses: [const PaymentState('PENDING')]);
      await _pump(tester, S38(api: api, now: () => _now, openUrl: (_) async => true), arg: 'FAMILY');
      await _tap(tester, 'Chuyển khoản VietQR');
      await _tap(tester, 'Thanh toán 199.999₫');
      expect(find.textContaining('nội dung DFOI42'), findsOneWidget);
      await tester.pumpWidget(const SizedBox()); // dispose: dừng hỏi
    });

    testWidgets('cổng chưa mở thì ở lại màn chọn và nói rõ', (tester) async {
      final api = _FakeApi()..checkoutError = const SubscriptionException(SubscriptionApi.gatewayOff);
      await _pump(tester, S38(api: api, now: () => _now, openUrl: (_) async => true), arg: 'FAMILY');
      await _tap(tester, 'Thanh toán 199.999₫');
      expect(find.text(SubscriptionApi.gatewayOff), findsOneWidget);
      expect(find.text('Thanh toán 199.999₫'), findsOneWidget);
    });

    group('DFOI-398: một thanh toán gói đang mở mỗi tài khoản', () {
      final open = SubscriptionPayment('old-1', 'FAMILY', 'VNPAY', 199999, 'PENDING', 'DFOI41', DateTime(2026, 10, 10, 8, 55));
      _FakeApi busy() => _FakeApi(history: [open], statuses: [const PaymentState('PENDING')])
        ..checkoutError = const SubscriptionException(SubscriptionApi.checkoutOpen);

      testWidgets('hỏi lại kèm giao dịch đang mở; huỷ thì đóng nó rồi mở thanh toán mới', (tester) async {
        final api = busy();
        await pumpS38(tester, api, arg: 'FAMILY');
        await _tap(tester, 'Thanh toán 199.999₫');
        await tester.pumpAndSettle();
        expect(find.text('Giao dịch chưa hoàn tất'), findsOneWidget);
        expect(find.textContaining('Gia đình\n199.999₫ qua VNPay\nMở lúc 08:55'), findsOneWidget);
        await tester.tap(find.text('Huỷ và thanh toán lại'));
        await tester.pump();
        await tester.pump();
        expect(api.cancelledPayments, ['old-1']);
        expect(api.checkouts.length, 2);
        expect(find.text('Đang chờ xác nhận thanh toán…'), findsOneWidget);
        await tester.pumpWidget(const SizedBox()); // dispose: dừng hỏi
      });

      testWidgets('"Để sau" không huỷ gì, ở lại màn chọn và nói rõ', (tester) async {
        final api = busy();
        await pumpS38(tester, api, arg: 'FAMILY');
        await _tap(tester, 'Thanh toán 199.999₫');
        await tester.pumpAndSettle();
        await tester.tap(find.text('Để sau'));
        await tester.pumpAndSettle();
        expect(api.cancelledPayments, isEmpty);
        expect(api.checkouts.length, 1);
        expect(find.text(SubscriptionApi.checkoutOpen), findsOneWidget);
      });

      testWidgets('giao dịch kia vừa trả xong thì không mở thanh toán thứ hai', (tester) async {
        final api = busy()..cancelResult = const PaymentState('PAID');
        await pumpS38(tester, api, arg: 'FAMILY');
        await _tap(tester, 'Thanh toán 199.999₫');
        await tester.pumpAndSettle();
        await tester.tap(find.text('Huỷ và thanh toán lại'));
        await tester.pumpAndSettle();
        expect(api.cancelledPayments, ['old-1']);
        expect(api.checkouts.length, 1);
        expect(find.text('Đang chờ xác nhận thanh toán…'), findsNothing);
        await tester.pump(const Duration(seconds: 5)); // toast tự tắt
      });
    });

    testWidgets('gia hạn sớm vẫn nhận diện gói hiện tại trên màn thanh toán', (tester) async {
      final api = _FakeApi(subs: [Subscription('FAMILY', DateTime(2026, 10, 1), DateTime(2026, 11, 1))]);
      await _pump(tester, S38(api: api, now: () => _now, openUrl: (_) async => true), arg: 'FAMILY');
      expect(find.text('Gói hiện tại'), findsOneWidget);
      expect(find.textContaining('nối tiếp ngày hết hạn'), findsNothing);
      expect(find.text('Thanh toán 199.999₫'), findsOneWidget);
    });
  });

  group('gói không bán (sellable) và chọn kỳ', () {
    test('sellable đọc từ cột, thiếu cột thì coi như còn bán', () {
      final row = {'code': 'GOLD', 'name': 'Gold Health', 'price_vnd': 399999, 'group_capacity': 7, 'max_groups': 3,
          'includes_consultation': false, 'sort': 3};
      expect(SubscriptionPackage.fromRow({...row, 'sellable': false}).sellable, isFalse);
      expect(SubscriptionPackage.fromRow(row).sellable, isTrue);
    });

    testWidgets('S39 không hiện gói sellable=false', (tester) async {
      await pumpS39(tester, _FakeApi(packages: _packages));
      expect(find.textContaining('Gold'), findsNothing);
      expect(find.text('Gia đình'), findsWidgets);
      expect(_banner('gold'), findsNothing);
      expect(_banner('family'), findsOneWidget);
    });

    testWidgets('S38 mở với gói không bán thì rơi về gói Gia đình', (tester) async {
      await pumpS38(tester, _FakeApi(packages: _packages), arg: 'GOLD');
      expect(find.text('Gia đình'), findsOneWidget);
      expect(find.textContaining('Gold'), findsNothing);
      expect(find.text('Thanh toán 199.999₫'), findsOneWidget);
    });

    testWidgets('DFOI-318: mở từ hộp thoại hết lượt với {package: GOLD} thì chọn sẵn Vàng', (tester) async {
      const two = [
        SubscriptionPackage(code: 'FAMILY', name: 'Gia đình', priceVnd: 179000, yearlyPriceVnd: 1790000, groupCapacity: 6, includesConsultation: false, sort: 2),
        SubscriptionPackage(code: 'GOLD', name: 'Sức khỏe là Vàng', priceVnd: 399000, yearlyPriceVnd: 3990000, groupCapacity: 6, includesConsultation: false, sort: 3),
      ];
      await pumpS38(tester, _FakeApi(packages: two), arg: const {'package': 'GOLD'});
      expect(find.text('Thanh toán 399.000₫'), findsOneWidget);
    });

    testWidgets('Fu 18/11: mở S38 cho một gói thì chỉ hỏi tháng/năm của gói đó, không liệt kê lại cả hai gói',
        (tester) async {
      const two = [
        SubscriptionPackage(code: 'FAMILY', name: 'Gia đình', priceVnd: 179000, yearlyPriceVnd: 1790000, groupCapacity: 6, includesConsultation: false, sort: 2),
        SubscriptionPackage(code: 'GOLD', name: 'Sức khỏe là Vàng', priceVnd: 399000, yearlyPriceVnd: 3990000, groupCapacity: 6, includesConsultation: false, sort: 3),
      ];
      final api = _FakeApi(packages: two);
      await pumpS38(tester, api, arg: const {'package': 'GOLD'});
      expect(find.byKey(const ValueKey('s38-locked-plan')), findsOneWidget);
      expect(find.text('Gia đình'), findsNothing);
      expect(_banner('gold'), findsOneWidget);
      expect(_banner('family'), findsNothing);
      expect(find.text('1 tháng'), findsOneWidget);
      await _tap(tester, '1 năm');
      expect(find.text('Thanh toán 3.990.000₫'), findsOneWidget);
      await _tap(tester, 'Thanh toán 3.990.000₫');
      await tester.pump();
      expect(api.checkouts.single.$1, 'GOLD');
      expect(api.periods.single, PlanPeriod.yearly);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('chọn Gold và "1 năm": nút hiện giá năm, checkout nhận kỳ yearly', (tester) async {
      const two = [
        SubscriptionPackage(code: 'FAMILY', name: 'Gia đình', priceVnd: 179000, yearlyPriceVnd: 1790000, groupCapacity: 6, includesConsultation: false, sort: 2),
        SubscriptionPackage(code: 'GOLD', name: 'Sức khỏe là Vàng', priceVnd: 399000, yearlyPriceVnd: 3990000, groupCapacity: 6, includesConsultation: false, sort: 3),
      ];
      final api = _FakeApi(packages: two);
      await pumpS38(tester, api);
      await _tap(tester, 'Sức khỏe là Vàng');
      await _tap(tester, '1 năm');
      expect(find.text('Thanh toán 3.990.000₫'), findsOneWidget);
      expect(find.textContaining('tiết kiệm 798.000₫'), findsOneWidget);
      await _tap(tester, 'Thanh toán 3.990.000₫');
      await tester.pump();
      expect(api.checkouts.single.$1, 'GOLD');
      expect(api.periods.single, PlanPeriod.yearly);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('DFOI-376 AC6: hai gói trả phí chỉ khác hạn mức, không còn tính năng riêng của Vàng', (tester) async {
      const two = [
        SubscriptionPackage(code: 'FAMILY', name: 'Gia đình', priceVnd: 179000, groupCapacity: 6, includesConsultation: false,
            sort: 2, monthlyCallQuota: 4, maxCallMinutes: 5, aiDailyLimit: 15),
        SubscriptionPackage(code: 'GOLD', name: 'Sức khỏe là Vàng', priceVnd: 399000, groupCapacity: 6, includesConsultation: false,
            sort: 3, monthlyCallQuota: 6, maxCallMinutes: 10, aiDailyLimit: 30),
      ];
      await pumpS38(tester, _FakeApi(packages: two));
      expect(find.textContaining('6 lượt gọi dược sĩ/tháng', findRichText: true), findsWidgets);
      for (final gone in ['ưu tiên ghép dược sĩ', 'chọn dược sĩ', 'tóm tắt sau phiên']) {
        expect(find.textContaining(gone, findRichText: true), findsNothing, reason: gone);
      }
    });
  });

  group('Fu 18/11: plan copy', () {
    const family = SubscriptionPackage(code: 'FAMILY', name: 'Gia đình là số 1', priceVnd: 179000, groupCapacity: 6,
        includesConsultation: false, sort: 2, monthlyCallQuota: 4, maxCallMinutes: 5, aiDailyLimit: 15);
    const gold = SubscriptionPackage(code: 'GOLD', name: 'Sức khỏe là Vàng', priceVnd: 399000, groupCapacity: 6,
        includesConsultation: false, sort: 3, monthlyCallQuota: 6, maxCallMinutes: 10, aiDailyLimit: 15);

    test('paid plans are short check-mark lines, AI line last', () {
      expect(planLines(family), [
        '1 nhóm, tối đa 6 người kể cả chủ nhóm',
        '4 lượt gọi dược sĩ/tháng cho cả nhóm, mỗi lượt 5 phút',
        'Trợ lý AI: tối đa 15 tin nhắn mỗi ngày',
      ]);
      expect(planLines(gold)[1], '6 lượt gọi dược sĩ/tháng cho cả nhóm, mỗi lượt 10 phút');
      for (final p in [family, gold]) {
        expect(planLines(p).join(), isNot(contains('tin/ngày')));
      }
    });

    test('AI quota is its own line, written out', () {
      expect(planAiLine(gold), 'Trợ lý AI: tối đa 15 tin nhắn mỗi ngày');
      const free = SubscriptionPackage(code: 'FREE', name: 'Miễn phí', priceVnd: 0, groupCapacity: 6,
          includesConsultation: false, sort: 1, aiDailyLimit: 5, aiWeeklyLimit: 5);
      expect(planAiLine(free), 'Trợ lý AI: tối đa 5 tin nhắn trong 7 ngày');
      expect(SubscriptionPackage.fromRow({'code': 'FREE', 'name': 'Miễn phí', 'price_vnd': 0, 'group_capacity': 6,
          'sort': 1, 'ai_weekly_limit': 5}).aiWeeklyLimit, 5);
    });

    testWidgets('S39 cards show check-mark lines with the AI line', (tester) async {
      await pumpS39(tester, _FakeApi(packages: const [family, gold]));
      expect(find.byKey(const ValueKey('plan-desc-FAMILY')), findsOneWidget);
      expect(find.byKey(const ValueKey('plan-desc-GOLD')), findsOneWidget);
      expect(find.text('Trợ lý AI: tối đa 15 tin nhắn mỗi ngày'), findsNWidgets(2));
      expect(find.textContaining('tin/ngày'), findsNothing);
      expect(find.byIcon(PhosphorIconsRegular.checkCircle), findsNWidgets(6));
    });
  });

  group('DFOI-373 plans', () {
    test('reads the new plan columns', () {
      final p = SubscriptionPackage.fromRow({
        'code': 'GOLD', 'name': 'Sức khỏe là Vàng', 'price_vnd': 399000, 'group_capacity': 6,
        'max_groups': 3, 'includes_consultation': false, 'sort': 3, 'sellable': true,
        'yearly_price_vnd': 3990000, 'monthly_call_quota': 6, 'trial_calls': 0, 'max_call_minutes': 10,
        'ai_daily_limit': 30,
      });
      expect(p.yearlyPriceVnd, 3990000);
      expect(p.monthlyCallQuota, 6);
      expect(p.maxCallMinutes, 10);
      expect(p.aiDailyLimit, 30);
      expect(p.priceFor(PlanPeriod.yearly), 3990000);
      expect(p.priceFor(PlanPeriod.monthly), 399000);
    });

    test('a row from before 096 still parses', () {
      final p = SubscriptionPackage.fromRow({
        'code': 'FAMILY', 'name': 'Gia đình', 'price_vnd': 199999, 'group_capacity': 6,
        'max_groups': 3, 'includes_consultation': false, 'sort': 2,
      });
      expect(p.yearlyPriceVnd, isNull);
      expect(p.monthlyCallQuota, 0);
      expect(p.priceFor(PlanPeriod.yearly), isNull);
    });

    test('a yearly period lasts one year after the current one ends', () {
      final subs = [Subscription('GOLD', DateTime(2026, 10, 5), DateTime(2026, 11, 5))];
      expect(nextPeriod('GOLD', subs, DateTime(2026, 10, 20), period: PlanPeriod.yearly),
          (DateTime(2026, 11, 5), DateTime(2027, 11, 5)));
    });
  });

  group('DFOI-385 · không xuống gói khi gói cao hơn còn hiệu lực', () {
    const both = [
      SubscriptionPackage(code: 'FREE', name: 'Miễn phí', priceVnd: 0, groupCapacity: 6, includesConsultation: false, sort: 1),
      SubscriptionPackage(code: 'FAMILY', name: 'Gia đình là số 1', priceVnd: 179000, yearlyPriceVnd: 1790000, groupCapacity: 6, includesConsultation: false, sort: 2),
      SubscriptionPackage(code: 'GOLD', name: 'Sức khỏe là Vàng', priceVnd: 399000, yearlyPriceVnd: 3990000, groupCapacity: 6, includesConsultation: false, sort: 3),
    ];
    final goldSub = [Subscription('GOLD', DateTime(2026, 10, 1), DateTime(2026, 11, 1))];
    final familySub = [Subscription('FAMILY', DateTime(2026, 10, 1), DateTime(2026, 11, 1))];

    testWidgets('S39 đang Vàng: "Gói hiện tại" + Gia hạn; Gia đình là số 1 không mua được tới khi hết hạn', (tester) async {
      await _pump(tester, S39(api: _FakeApi(packages: both, subs: goldSub), now: () => _now));
      expect(find.byKey(const ValueKey('plan-current')), findsOneWidget);
      expect(find.text('Gia hạn Sức khỏe là Vàng'), findsOneWidget);
      expect(find.byKey(const ValueKey('plan-lower-FAMILY')), findsOneWidget);
      expect(find.text('Dùng được khi gói hiện tại hết hạn (01/11/2026)'), findsOneWidget);
      expect(find.textContaining('Mua Gia đình là số 1'), findsNothing);
      expect(find.textContaining('Nâng cấp lên Gia đình'), findsNothing);
    });

    testWidgets('S39 đang Gia đình là số 1: Vàng là "Nâng cấp lên …", không bị chặn', (tester) async {
      await _pump(tester, S39(api: _FakeApi(packages: both, subs: familySub), now: () => _now));
      expect(find.text('Gia hạn Gia đình là số 1'), findsOneWidget);
      expect(find.text('Nâng cấp lên Sức khỏe là Vàng'), findsOneWidget);
      expect(find.byKey(const ValueKey('plan-lower-GOLD')), findsNothing);
    });

    testWidgets('S38 đang Vàng: Gia đình là số 1 mờ, không chọn được; mở với gói Gia đình vẫn chọn Vàng', (tester) async {
      final api = _FakeApi(packages: both, subs: goldSub);
      await pumpS38(tester, api, arg: {'package': 'FAMILY'});
      expect(find.byKey(const ValueKey('s38-lower-FAMILY')), findsOneWidget);
      await tester.ensureVisible(find.byKey(const ValueKey('s38-lower-FAMILY')));
      await tester.tap(find.byKey(const ValueKey('s38-lower-FAMILY')));
      await tester.pumpAndSettle();
      expect(find.text('Thanh toán 399.000₫'), findsOneWidget, reason: 'vẫn là gói Vàng (gia hạn)');
      await _tap(tester, 'Thanh toán 399.000₫');
      expect(api.checkouts.single.$1, 'GOLD');
    });
  });
}
