import 'dart:convert';

import 'package:drfamilyoi_mobile_pharmacist/features/consultation/consultation_repository.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/orders/order_api.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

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
    expect(a('DELIVERED'), {OrderAction.complain});
    expect(a('CANCELLED'), <OrderAction>{});
  });

  test('received posts to the order and parses the reply', () async {
    late http.Request sent;
    final api = HttpOrderApi(
      client: MockClient((r) async {
        sent = r;
        return http.Response(jsonEncode({...orderJson('DELIVERED'), 'addedPlans': 1}), 200,
            headers: {'content-type': 'application/json; charset=utf-8'});
      }),
      baseUrl: Uri.parse('https://be.test'),
      identity: () => const ConsultationIdentity('u', 'tok'),
    );
    final o = await api.received('o1');
    expect(sent.url.path, '/api/v1/orders/o1/received');
    expect(sent.headers['Authorization'], 'Bearer tok');
    expect(o.status, OrderStatus.delivered);
  });

  test('a 409 maps to a readable message', () {
    expect(const OrderFailure(409, 'a paid order cannot be cancelled').message,
        'Đơn đã thanh toán không huỷ được. Có vấn đề thì gửi khiếu nại.');
  });
}
