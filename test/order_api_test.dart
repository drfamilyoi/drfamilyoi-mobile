import 'dart:convert';

import 'package:drfamilyoi_mobile_pharmacist/features/consultation/consultation_repository.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/orders/order_api.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/orders/prescription_rx.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

/// `OrderStatus.awaitingPayment` → `AWAITING_PAYMENT`, như máy chủ.
String wireStatus(OrderStatus s) => s.name.replaceAllMapped(RegExp('[A-Z]'), (m) => '_${m[0]}').toUpperCase();

/// Lọc như `order_list` của 155 (DFOI-472): [status] cách nhau dấu phẩy, `GONE` = đơn đã rời [me].
bool serverMatch(Order o, String? status, {String? me}) {
  if (status == null) return true;
  final wanted = status.split(',');
  if (me != null && o.pharmacistId != me) return wanted.contains('GONE');
  return wanted.contains(wireStatus(o.status));
}

Map<String, dynamic> orderJson(String status, {String? pharmacist = 'ph', String method = 'DELIVERY'}) => {
  'id': 'o1', 'code': 'DH000001', 'status': status, 'forMemberName': 'Mẹ', 'pharmacistId': pharmacist,
  'pharmacistName': 'NT An', 'pharmacyName': 'Nhà thuốc An', 'sessionId': 's1', 'deliveryMethod': method,
  'deliveryAddress': '12 Lê Lợi', 'deliveryFeeVnd': 10000, 'subtotalVnd': 190000, 'totalVnd': 200000,
  'cancelReason': null, 'createdAt': '2026-11-24T03:00:00Z',
  'items': [{'id': 'i1', 'name': 'Paracetamol 500mg', 'quantity': 2, 'unitPriceVnd': 50000, 'available': true}],
};

void main() {
  test('parses an order', () {
    final o = Order.fromJson(orderJson('AWAITING_PAYMENT'));
    expect(o.status, OrderStatus.awaitingPayment);
    expect(o.totalVnd, 200000);
    expect(o.items.single.unitPriceVnd, 50000);
    expect(o.statusLabel, 'Chờ thanh toán');
  });

  test('labels depend on pickup and on whether a pharmacy is assigned', () {
    expect(Order.fromJson(orderJson('SHIPPING', method: 'PICKUP')).statusLabel, 'Sẵn sàng lấy');
    expect(Order.fromJson(orderJson('SHIPPING')).statusLabel, 'Đang giao');
    expect(Order.fromJson(orderJson('CANNOT_FULFIL', pharmacist: null)).statusLabel, 'Chưa có nhà thuốc nhận đơn này');
  });

  test('actions follow DFOI-459: cancel only before payment, received only while shipping', () {
    Set<OrderAction> a(String s) => orderActions(Order.fromJson(orderJson(s)));
    expect(a('PENDING'), {OrderAction.cancel});
    expect(a('AWAITING_PAYMENT'), {OrderAction.pay, OrderAction.cancel});
    expect(a('CANNOT_FULFIL'), {OrderAction.transfer, OrderAction.cancel});
    expect(a('SHIPPING'), {OrderAction.received, OrderAction.complain});
    // A reported delivery issue keeps the customer able to confirm a late parcel or complain.
    expect(a('DELIVERY_FAILED'), {OrderAction.received, OrderAction.complain});
    expect(a('DELIVERED'), {OrderAction.complain});
    expect(a('CANCELLED'), <OrderAction>{});
  });

  test('received posts to the order and parses the reply', () async {
    late http.Request sent;
    final api = HttpOrderApi(
      client: MockClient((r) async {
        sent = r;
        return http.Response(jsonEncode({...orderJson('DELIVERED'), 'addedPlans': 2, 'scheduledPlans': 1}), 200,
            headers: {'content-type': 'application/json; charset=utf-8'});
      }),
      baseUrl: Uri.parse('https://be.test'),
      identity: () => const ConsultationIdentity('u', 'tok'),
    );
    final o = await api.received('o1');
    expect(sent.url.path, '/api/v1/orders/o1/received');
    expect(sent.headers['Authorization'], 'Bearer tok');
    expect(o.status, OrderStatus.delivered);
    expect(o.addedPlans, 2);
    expect(o.scheduledPlans, 1);
  });

  test('DFOI-472: list sends role, status, limit and the cursor; reads next', () async {
    final sent = <Uri>[];
    final api = HttpOrderApi(
      client: MockClient((r) async {
        sent.add(r.url);
        return http.Response(jsonEncode({'items': [orderJson('PENDING')], 'next': '2026-11-24T03:00:00.123+00:00'}), 200,
            headers: {'content-type': 'application/json; charset=utf-8'});
      }),
      baseUrl: Uri.parse('https://be.test'),
      identity: () => const ConsultationIdentity('u', 'tok'),
    );
    final page = await api.mine(status: 'PENDING,ACCEPTED,CANNOT_FULFIL');
    expect(page.items.single.id, 'o1');
    expect(page.next, '2026-11-24T03:00:00.123+00:00');
    await api.pharmacistOrders(before: page.next);
    expect(sent[0].path, '/api/v1/orders');
    expect(sent[0].queryParameters, {'role': 'USER', 'limit': '${OrderPage.size}', 'status': 'PENDING,ACCEPTED,CANNOT_FULFIL'});
    expect(sent[1].queryParameters, {'role': 'PHARMACIST', 'limit': '${OrderPage.size}', 'before': '2026-11-24T03:00:00.123+00:00'});
  });

  test('a 409 maps to a readable message', () {
    expect(const OrderFailure(409, 'a paid order cannot be cancelled').message,
        'Đơn đã thanh toán không huỷ được. Có vấn đề thì gửi khiếu nại.');
  });

  test('parses substitutes, member id and history', () {
    final o = Order.fromJson({
      ...orderJson('ACCEPTED'),
      'forMemberId': 'm1',
      'userName': 'Lan',
      'note': 'Giao giờ hành chính',
      'items': [
        {'id': 'i1', 'drugId': 'd1', 'name': 'Paracetamol 500mg', 'quantity': 2, 'available': true,
         'substitute': {'drugId': 'd2', 'name': 'Efferalgan 500mg', 'quantity': 2, 'note': 'Cùng hoạt chất'}},
      ],
      'history': [
        {'pharmacistName': 'NT Bình', 'routedAt': '2026-11-24T03:00:00Z', 'outcome': 'TIMEOUT', 'reason': null},
      ],
    });
    expect(o.forMemberId, 'm1');
    expect(o.userName, 'Lan');
    expect(o.items.single.drugId, 'd1');
    expect(o.items.single.substitute!.name, 'Efferalgan 500mg');
    expect(o.history.single.outcome, 'TIMEOUT');
    expect(o.hasPendingSubstitute, isTrue);
  });

  test('create sends the cart, never an amount', () async {
    late http.Request sent;
    final api = HttpOrderApi(
      client: MockClient((r) async {
        sent = r;
        return http.Response(jsonEncode(orderJson('PENDING')), 200, headers: {'content-type': 'application/json; charset=utf-8'});
      }),
      baseUrl: Uri.parse('https://be.test'),
      identity: () => const ConsultationIdentity('u', 'tok'),
    );
    await api.create(const OrderDraft(pickup: false, deliveryAddress: '12 Lê Lợi', forMemberId: 'm1',
        lines: [(drugId: 'd1', quantity: 2)]));
    expect(sent.url.path, '/api/v1/orders');
    expect(jsonDecode(sent.body), {
      'forMemberId': 'm1', 'deliveryMethod': 'DELIVERY', 'deliveryAddress': '12 Lê Lợi',
      'items': [{'drugId': 'd1', 'quantity': 2}],
    });
  });

  test('pharmacist actions follow DFOI-457', () {
    Set<PharmacistOrderAction> a(String s, {String? holder = 'ph'}) =>
        pharmacistOrderActions(Order.fromJson(orderJson(s, pharmacist: holder)), 'ph');
    expect(a('PENDING'), {PharmacistOrderAction.accept, PharmacistOrderAction.refuse});
    expect(a('ACCEPTED'), {PharmacistOrderAction.price, PharmacistOrderAction.substitute, PharmacistOrderAction.refuse,
        PharmacistOrderAction.cancel, PharmacistOrderAction.chat});
    expect(a('AWAITING_PAYMENT'), {PharmacistOrderAction.cancel, PharmacistOrderAction.chat});
    expect(a('SHIPPING'), {PharmacistOrderAction.chat}); // AC4: no cancel once paid
    expect(a('DELIVERY_FAILED'), {PharmacistOrderAction.chat});
    expect(a('PENDING', holder: 'someone-else'), <PharmacistOrderAction>{});
  });

  test('price posts per-line decisions and the fee', () async {
    late http.Request sent;
    final api = HttpOrderApi(
      client: MockClient((r) async {
        sent = r;
        return http.Response(jsonEncode(orderJson('AWAITING_PAYMENT')), 200, headers: {'content-type': 'application/json; charset=utf-8'});
      }),
      baseUrl: Uri.parse('https://be.test'),
      identity: () => const ConsultationIdentity('ph', 'tok'),
    );
    await api.price('o1', [
      (id: 'i1', unitPriceVnd: 50000, available: true),
      (id: 'i2', unitPriceVnd: null, available: false),
    ], 10000);
    expect(sent.url.path, '/api/v1/orders/o1/price');
    // 183: liều khoá theo toa — lên đơn không bao giờ gửi rx.
    expect(jsonDecode(sent.body), {
      'items': [
        {'id': 'i1', 'unitPriceVnd': 50000, 'available': true},
        {'id': 'i2', 'available': false},
      ],
      'deliveryFeeVnd': 10000,
    });
  });

  test('DFOI-498: delivery fee is 0 to 100.000 ₫', () {
    const message = 'Nhập phí giao hàng từ 0 đến 100.000 ₫.';
    expect(deliveryFeeError('0'), isNull);
    expect(deliveryFeeError(' 100000 '), isNull);
    expect(deliveryFeeError('100001'), message);
    expect(deliveryFeeError('-1'), message);
    expect(deliveryFeeError(''), message);
    expect(deliveryFeeError(null), message);
    expect(deliveryFeeError('10.000'), message);
  });

  test('DFOI-497: items parse rx, the original and the reason', () {
    final item = OrderItem.fromJson({
      'id': 'i1', 'name': 'A', 'quantity': 1,
      'rx': {'days': 5}, 'rxOriginal': {'days': 7}, 'rxReason': 'Toa ghi 5 ngày',
    });
    expect(item.rx, const Rx(days: 5));
    expect(item.rxOriginal, const Rx(days: 7));
    expect(item.rxReason, 'Toa ghi 5 ngày');
    expect(OrderItem.fromJson({'id': 'i2', 'name': 'B', 'quantity': 1, 'rx': null}).rx, isNull);
  });
}
