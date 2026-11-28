import 'package:drfamilyoi_mobile_pharmacist/features/orders/order_api.dart';
import 'package:drfamilyoi_mobile_pharmacist/pharmacist/screens/orders.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

import 'order_api_test.dart' show orderJson, serverMatch;

class FakePharmacistOrders implements PharmacistOrderApi {
  Order current;
  final calls = <String>[];
  FakePharmacistOrders(this.current);
  final statusCalls = <String?>[];
  @override
  Future<OrderPage> pharmacistOrders({String? status, String? before}) async {
    statusCalls.add(status);
    return OrderPage([if (serverMatch(current, status, me: 'ph')) current]);
  }
  @override
  Future<Order> detail(String id) async => current;
  @override
  Future<Order> accept(String id) async {
    calls.add('accept');
    return current = Order.fromJson(orderJson('ACCEPTED'));
  }
  @override
  Future<Order> refuse(String id, String reason) async {
    calls.add('refuse:$reason');
    return current = Order.fromJson(orderJson('CANNOT_FULFIL'));
  }
  @override
  Future<Order> price(String id, List<OrderPriceLine> lines, int deliveryFeeVnd) async {
    calls.add('price:${lines.map((l) => '${l.id}=${l.unitPriceVnd}').join(',')}:$deliveryFeeVnd');
    return current = Order.fromJson(orderJson('AWAITING_PAYMENT'));
  }
  @override
  Future<Order> cancelWithReason(String id, String reason) async {
    calls.add('cancel:$reason');
    return current = Order.fromJson(orderJson('CANCELLED'));
  }
  @override
  Future<Order> proposeSubstitute(String id, String itemId, {required String drugId, required int quantity, String? note}) async {
    calls.add('substitute:$itemId:$drugId:$quantity');
    return current;
  }
}

Future<void> _detail(WidgetTester t, FakePharmacistOrders api) async {
  GoogleFonts.config.allowRuntimeFetching = false;
  t.view.physicalSize = const Size(800, 1800);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await t.pumpWidget(MaterialApp(home: P59OrderDetail(orderId: 'o1', api: api, me: 'ph', openChat: (_, _) async {})));
  await t.pumpAndSettle();
}

void main() {
  testWidgets('list puts an order under its tab', (t) async {
    GoogleFonts.config.allowRuntimeFetching = false;
    await t.pumpWidget(MaterialApp(home: P59Orders(api: FakePharmacistOrders(Order.fromJson(orderJson('PENDING'))), me: 'ph')));
    await t.pumpAndSettle();
    expect(find.text('Đơn thuốc'), findsOneWidget);
    expect(find.textContaining('DFOI-457'), findsNothing);
    expect(find.text('DH000001'), findsOneWidget);
    await t.tap(find.text('Đã giao'));
    await t.pumpAndSettle();
    expect(find.text('DH000001'), findsNothing);
  });

  testWidgets('DFOI-472: each tab asks the server; "Đã huỷ" includes orders that left me', (t) async {
    GoogleFonts.config.allowRuntimeFetching = false;
    final api = FakePharmacistOrders(Order.fromJson(orderJson('PENDING', pharmacist: 'other')));
    await t.pumpWidget(MaterialApp(home: P59Orders(api: api, me: 'ph')));
    await t.pumpAndSettle();
    expect(api.statusCalls, ['PENDING']);
    expect(find.text('DH000001'), findsNothing);
    await t.tap(find.text('Đã huỷ'));
    await t.pumpAndSettle();
    expect(api.statusCalls.last, 'CANCELLED,CANNOT_FULFIL,GONE');
    expect(find.text('Đã chuyển đi'), findsOneWidget);
  });

  testWidgets('AC1: Nhận đơn → ACCEPTED', (t) async {
    final api = FakePharmacistOrders(Order.fromJson(orderJson('PENDING')));
    await _detail(t, api);
    await t.tap(find.byKey(const ValueKey('p59-accept')));
    await t.pumpAndSettle();
    expect(api.calls, ['accept']);
    expect(find.text('Đang soạn'), findsWidgets);
  });

  testWidgets('AC3: cancelling without a reason is blocked', (t) async {
    final api = FakePharmacistOrders(Order.fromJson(orderJson('AWAITING_PAYMENT')));
    await _detail(t, api);
    await t.tap(find.byKey(const ValueKey('p59-cancel')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('p59-reason-ok')));
    await t.pumpAndSettle();
    expect(api.calls, isEmpty);
    await t.enterText(find.byKey(const ValueKey('p59-reason')), 'Khách không nghe máy');
    await t.tap(find.byKey(const ValueKey('p59-reason-ok')));
    await t.pumpAndSettle();
    expect(api.calls, ['cancel:Khách không nghe máy']);
  });

  testWidgets('AC4: a paid order offers no cancel', (t) async {
    await _detail(t, FakePharmacistOrders(Order.fromJson(orderJson('SHIPPING'))));
    expect(find.byKey(const ValueKey('p59-cancel')), findsNothing);
  });

  testWidgets('AC2: p60 sends the typed price and fee', (t) async {
    final api = FakePharmacistOrders(Order.fromJson({...orderJson('ACCEPTED'),
      'items': [{'id': 'i1', 'name': 'Paracetamol 500mg', 'quantity': 2, 'available': true}]}));
    GoogleFonts.config.allowRuntimeFetching = false;
    t.view.physicalSize = const Size(800, 1800);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(home: P60PriceOrder(order: api.current, api: api)));
    await t.pumpAndSettle();
    expect(find.text('DH000001'), findsOneWidget);
    expect(find.textContaining('p60'), findsNothing);
    await t.enterText(find.byKey(const ValueKey('p60-price-i1')), '50000');
    await t.enterText(find.byKey(const ValueKey('p60-fee')), '10000');
    await t.tap(find.byKey(const ValueKey('p60-submit')));
    await t.pumpAndSettle();
    expect(api.calls, ['price:i1=50000:10000']);
  });
}
