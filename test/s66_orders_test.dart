import 'package:drfamilyoi_mobile_pharmacist/features/ai/medication_check.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/orders/order_api.dart';
import 'package:drfamilyoi_mobile_pharmacist/prototype/design.dart' show ShellCard;
import 'package:drfamilyoi_mobile_pharmacist/screens/orders/s66_orders.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'order_api_test.dart' show orderJson;

class FakeOrders implements OrderApi {
  Order current;
  final calls = <String>[];
  int failMine = 0;
  FakeOrders(this.current);
  @override
  Future<List<Order>> mine() async {
    if (failMine > 0) {
      failMine--;
      throw Exception('offline');
    }
    return [current];
  }
  @override
  Future<Order> detail(String id) async => current;
  @override
  Future<Order> cancel(String id) async {
    calls.add('cancel');
    return current = Order.fromJson(orderJson('CANCELLED'));
  }
  @override
  Future<Order> transfer(String id) async => current;
  @override
  Future<Order> received(String id) async {
    calls.add('received');
    return current = Order.fromJson({...orderJson('DELIVERED'), 'addedPlans': 1});
  }
  @override
  Future<OrderCheckout> checkout(String id, String gateway) async => throw UnimplementedError();
  @override
  Future<String> paymentStatus(String paymentId) async => 'PENDING';
  @override
  Future<Order> create(OrderDraft draft) async => current;
  @override
  Future<Order> answerSubstitute(String id, String itemId, bool accept) async {
    calls.add('answer:$itemId:$accept');
    return current;
  }
}

Future<void> openDetail(WidgetTester t, FakeOrders api) async {
  t.view.physicalSize = const Size(800, 1600);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await t.pumpWidget(MaterialApp(home: S66OrderDetail(orderId: 'o1', api: api)));
  await t.pumpAndSettle();
}

void main() {
  testWidgets('DFOI-478: list load failure shows ConnectionRetry, retry reloads', (t) async {
    final api = FakeOrders(Order.fromJson(orderJson('AWAITING_PAYMENT')))..failMine = 1;
    await t.pumpWidget(MaterialApp(home: S66OrderList(api: api)));
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('s66-error')), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('s66-retry')));
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('s66-error')), findsNothing);
    expect(find.text('DH000001'), findsOneWidget);
  });

  testWidgets('DFOI-478: empty filter shows a Panel', (t) async {
    await t.pumpWidget(MaterialApp(home: S66OrderList(api: FakeOrders(Order.fromJson(orderJson('AWAITING_PAYMENT'))))));
    await t.pumpAndSettle();
    await t.tap(find.text('Đã huỷ'));
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('s66-empty')), findsOneWidget);
  });

  testWidgets('list shows code, status and total', (t) async {
    await t.pumpWidget(MaterialApp(home: S66OrderList(api: FakeOrders(Order.fromJson(orderJson('AWAITING_PAYMENT'))))));
    await t.pumpAndSettle();
    expect(find.text('DH000001'), findsOneWidget);
    expect(find.text('Chờ thanh toán'), findsWidgets);
    expect(find.textContaining('200.000'), findsOneWidget);
    // DFOI-476: the card is an InkWell inside ShellCard, so a tap shows a ripple.
    expect(find.descendant(of: find.byType(ShellCard), matching: find.byType(InkWell)), findsOneWidget);
  });

  testWidgets('AC2: shipping → "Đã nhận hàng" marks it delivered', (t) async {
    final api = FakeOrders(Order.fromJson(orderJson('SHIPPING')));
    await openDetail(t, api);
    await t.tap(find.byKey(const ValueKey('s66-received')));
    await t.pumpAndSettle();
    expect(api.calls, ['received']);
    expect(find.text('Đã giao'), findsOneWidget);
    expect(find.byKey(const ValueKey('s66-received')), findsNothing);
  });

  testWidgets('AC3: a paid order has no cancel, only Khiếu nại', (t) async {
    await openDetail(t, FakeOrders(Order.fromJson(orderJson('SHIPPING'))));
    expect(find.byKey(const ValueKey('s66-cancel')), findsNothing);
    expect(find.byKey(const ValueKey('s66-complain')), findsOneWidget);
  });

  testWidgets('AC1: awaiting payment → cancel after confirming', (t) async {
    final api = FakeOrders(Order.fromJson(orderJson('AWAITING_PAYMENT')));
    await openDetail(t, api);
    expect(find.byKey(const ValueKey('s66-pay')), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('s66-cancel')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('s66-cancel-confirm')));
    await t.pumpAndSettle();
    expect(api.calls, ['cancel']);
    expect(find.text('Đã huỷ'), findsOneWidget);
  });

  Map<String, dynamic> withSubstitute() => {
    ...orderJson('ACCEPTED'),
    'forMemberId': 'm1',
    'items': [
      {'id': 'i1', 'drugId': 'd1', 'name': 'Paracetamol 500mg', 'quantity': 2, 'available': true,
       'substitute': {'drugId': 'd2', 'name': 'Efferalgan 500mg', 'quantity': 2}},
    ],
  };

  testWidgets('AC1: "Chọn thuốc này" re-checks interactions, then accepts', (t) async {
    final api = FakeOrders(Order.fromJson(withSubstitute()));
    final checked = <(List<String>, String?)>[];
    t.view.physicalSize = const Size(800, 1600);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(home: S66OrderDetail(orderId: 'o1', api: api,
        check: (names, patientId) async {
          checked.add((names, patientId));
          return const MedicationCheck(risk: 'NONE');
        })));
    await t.pumpAndSettle();
    expect(find.textContaining('Efferalgan 500mg'), findsWidgets);
    await t.tap(find.byKey(const ValueKey('sub-accept-i1')));
    await t.pumpAndSettle();
    expect(checked.single.$1, ['Efferalgan 500mg']);
    expect(checked.single.$2, 'm1');
    expect(api.calls, ['answer:i1:true']);
  });

  testWidgets('refusing a substitute sends accept=false', (t) async {
    final api = FakeOrders(Order.fromJson(withSubstitute()));
    await openDetail(t, api);
    await t.tap(find.byKey(const ValueKey('sub-refuse-i1')));
    await t.pumpAndSettle();
    expect(api.calls, ['answer:i1:false']);
  });
}
