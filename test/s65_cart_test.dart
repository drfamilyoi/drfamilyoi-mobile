import 'package:drfamilyoi_mobile_pharmacist/features/ai/medication_check.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/orders/cart.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/orders/order_api.dart';
import 'package:drfamilyoi_mobile_pharmacist/screens/orders/shop.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 's66_orders_test.dart' show FakeOrders;
import 'order_api_test.dart' show orderJson;

class _Orders extends FakeOrders {
  OrderDraft? sent;
  _Orders() : super(Order.fromJson(orderJson('PENDING')));
  @override
  Future<Order> create(OrderDraft draft) async {
    sent = draft;
    return current;
  }
}

Future<void> _open(WidgetTester t, _Orders api, MedicationCheck check) async {
  t.view.physicalSize = const Size(800, 1600);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  cart.clear();
  cart.add('d1', 'Warfarin 5mg');
  await t.pumpWidget(MaterialApp(
    routes: {'s66': (_) => const Text('S66 opened')},
    home: S65Cart(
      api: api,
      check: (names, patientId) async => check,
      members: () async => [(id: 'm1', name: 'Mẹ')],
      myAddress: () async => '12 Lê Lợi',
    ),
  ));
  await t.pumpAndSettle();
}

void main() {
  testWidgets('AC2: a conflict warns, the user can still send; AC3: order goes out, cart empties', (t) async {
    final api = _Orders();
    const conflict = MedicationCheck(risk: 'HIGH', conflicts: [
      MedicationConflict(type: 'INTERACTION', risk: 'HIGH', drugs: ['Warfarin', 'Aspirin'], evidence: '',
          message: 'Warfarin + Aspirin: tăng nguy cơ chảy máu.', source: ''),
    ]);
    await _open(t, api, conflict);
    await t.tap(find.text('Mẹ'));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('s65-send')));
    await t.pumpAndSettle();
    expect(find.textContaining('tăng nguy cơ chảy máu'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('s65-send-anyway')));
    await t.pumpAndSettle();
    expect(api.sent!.forMemberId, 'm1');
    expect(api.sent!.deliveryAddress, '12 Lê Lợi');
    expect(api.sent!.lines.single.drugId, 'd1');
    expect(cart.value, isEmpty);
    expect(find.text('S66 opened'), findsOneWidget);
  });

  testWidgets('going back from the warning sends nothing', (t) async {
    final api = _Orders();
    await _open(t, api, const MedicationCheck(risk: 'CAUTION', conflicts: [
      MedicationConflict(type: 'DUPLICATE', risk: 'CAUTION', drugs: ['Warfarin'], evidence: '', message: 'Trùng hoạt chất.', source: ''),
    ]));
    await t.tap(find.byKey(const ValueKey('s65-send')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('s65-edit-cart')));
    await t.pumpAndSettle();
    expect(api.sent, isNull);
    expect(cart.value, isNotEmpty);
  });
}
