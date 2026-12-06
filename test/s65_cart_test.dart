import 'dart:async';

import 'package:drfamilyoi_mobile_pharmacist/features/ai/medication_check.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/orders/cart.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/orders/order_api.dart';
import 'package:drfamilyoi_mobile_pharmacist/screens/orders/shop.dart';
import 'package:drfamilyoi_mobile_pharmacist/screens/orders/medicine_product_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 's66_orders_test.dart' show FakeOrders;
import 'order_api_test.dart' show orderJson;
import 'address_book_test.dart' show FakeAddressBook, home;

class _Orders extends FakeOrders {
  OrderDraft? sent;
  Completer<Order>? pending;
  int sends = 0;
  _Orders() : super(Order.fromJson(orderJson('PENDING')));
  @override
  Future<Order> create(OrderDraft draft) async {
    sent = draft;
    sends++;
    return pending == null ? current : await pending!.future;
  }
}

Future<void> _open(WidgetTester t, _Orders api, MedicationCheck check) async {
  t.view.physicalSize = const Size(800, 1600);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  cart.clear();
  addTearDown(cart.clear);
  cart.add('d1', 'Warfarin 5mg', packaging: 'Hộp 30 viên', dosageForm: 'Viên nén',
    imageUrl: 'https://example.invalid/warfarin.webp');
  await t.pumpWidget(MaterialApp(
    routes: {'s66': (_) => const Text('S66 opened')},
    home: S65Cart(
      api: api,
      check: (names, patientId) async => check,
      members: () async => [(id: 'm1', name: 'Mẹ')],
      addresses: FakeAddressBook()..items.add(home),
    ),
  ));
  await t.pumpAndSettle();
}

void main() {
  testWidgets('swiping left exposes deletion and removes the entire chosen line', (t) async {
    await _open(t, _Orders(), const MedicationCheck(risk: 'NONE'));
    cart.setQuantity('d1', Cart.maxQuantity);
    cart.add('d2', 'Thuốc khác');
    await t.pumpAndSettle();
    final plus = find.byKey(const ValueKey('s65-plus-d1'));
    expect(t.widget<IconButton>(plus).onPressed, isNull);

    final row = find.byKey(const ValueKey('s65-swipe-d1'));
    await t.drag(row, const Offset(-550, 0));
    await t.pumpAndSettle();
    expect(find.text('Xoá thuốc khỏi giỏ?'), findsOneWidget);
    await t.tap(find.text('Giữ lại'));
    await t.pumpAndSettle();
    expect(cart.quantityOf('d1'), Cart.maxQuantity);

    await t.drag(row, const Offset(-550, 0));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('s65-confirm-remove')));
    await t.pumpAndSettle();
    expect(cart.value.single.drugId, 'd2');
    expect(row, findsNothing);
  });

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
    expect(api.sent!.deliveryAddress, home.deliveryText);
    expect(api.sent!.lines.single.drugId, 'd1');
    expect(cart.value, isEmpty);
    expect(find.text('S66 opened'), findsOneWidget);
  });

  testWidgets('cart sends prescription line references without catalog IDs', (t) async {
    final api = _Orders();
    await _open(t, api, const MedicationCheck(risk: 'NONE'));
    cart.clear();
    cart.add('rx:0', 'Thuốc từ toa', prescriptionId: 'rx', prescriptionLine: 0);
    cart.setQuantity('rx:0', 2);
    await t.pumpAndSettle();
    expect(find.textContaining('Nhà thuốc đã tư vấn toa'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('s65-send')));
    await t.pumpAndSettle();
    expect(api.sent!.toJson()['prescriptionId'], 'rx');
    expect(api.sent!.toJson()['items'], [{'prescriptionLine': 0, 'quantity': 2}]);
    expect(cart.value, isEmpty);
  });

  testWidgets('quoted cart totals pickup and creates an order ready for payment', (t) async {
    final api = _Orders()..current = Order.fromJson(orderJson('AWAITING_PAYMENT'));
    await _open(t, api, const MedicationCheck(risk: 'NONE'));
    cart.clear();
    cart.add('rx:0', 'Thuốc từ toa', packaging: 'Hộp 10 viên',
        prescriptionId: 'rx', prescriptionLine: 0, unitPriceVnd: 25000,
        quoteDeliveryFeeVnd: 12000);
    cart.setQuantity('rx:0', 2);
    await t.pumpAndSettle();
    expect(find.text('Tiếp tục thanh toán'), findsOneWidget);
    expect(find.text('Gửi cho dược sĩ'), findsNothing);
    expect(find.textContaining('62.000'), findsOneWidget);
    await t.ensureVisible(find.text('Lấy tại nhà thuốc'));
    await t.tap(find.text('Lấy tại nhà thuốc'));
    await t.pumpAndSettle();
    expect(find.textContaining('50.000'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('s65-send')));
    await t.pumpAndSettle();
    expect(api.sends, 1);
    expect(api.sent!.pickup, isTrue);
    expect(api.sent!.toJson()['items'], [{'prescriptionLine': 0, 'quantity': 2}]);
    expect(find.text('S66 opened'), findsOneWidget);
  });

  testWidgets('cart keeps catalogue details and shows progress until submission completes', (t) async {
    final api = _Orders()..pending = Completer<Order>();
    await _open(t, api, const MedicationCheck(risk: 'NONE'));
    expect(find.text('Hộp 30 viên'), findsOneWidget);
    expect(find.text('Viên nén'), findsOneWidget);
    expect(t.widget<MedicineProductImage>(find.byType(MedicineProductImage)).size, 68);
    await t.tap(find.byKey(const ValueKey('s65-send')));
    await t.pump();
    await t.pump();
    expect(find.text('Đang gửi đơn cho dược sĩ'), findsOneWidget);
    expect(find.byKey(const ValueKey('s65-progress-barrier')), findsOneWidget);
    expect(find.byKey(const ValueKey('s65-send')).hitTestable(), findsNothing);
    expect(api.sends, 1);
    expect(cart.value, isNotEmpty);

    api.pending!.complete(api.current);
    await t.pumpAndSettle();
    expect(find.text('S66 opened'), findsOneWidget);
    expect(cart.value, isEmpty);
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
  testWidgets('DFOI-479: an empty book opens the add form straight away; the new address is selected', (t) async {
    final api = _Orders();
    final book = FakeAddressBook();
    cart.clear();
    addTearDown(cart.clear);
    cart.add('d1', 'Paracetamol 500mg');
    await t.pumpWidget(MaterialApp(
      routes: {'s66': (_) => const Text('S66 opened')},
      home: S65Cart(api: api, check: (n, p) async => const MedicationCheck(risk: 'NONE', conflicts: []),
          members: () async => [], addresses: book),
    ));
    await t.pumpAndSettle();
    expect(find.text('Thêm địa chỉ giao hàng'), findsOneWidget);
    await t.ensureVisible(find.byKey(const ValueKey('s65-address')));
    await t.tap(find.byKey(const ValueKey('s65-address')));
    await t.pumpAndSettle();
    expect(find.text('Thêm địa chỉ'), findsOneWidget); // form, không phải danh sách
    await t.enterText(find.byKey(const ValueKey('s67-name')), 'An');
    await t.enterText(find.byKey(const ValueKey('s67-phone')), '0912345678');
    await t.ensureVisible(find.byKey(const ValueKey('s67-province')));
    await t.tap(find.byKey(const ValueKey('s67-province')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('province-79')));
    await t.pumpAndSettle();
    await t.ensureVisible(find.byKey(const ValueKey('s67-ward')));
    await t.tap(find.byKey(const ValueKey('s67-ward')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('ward-26734')));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const ValueKey('s67-street')), '1 Lê Duẩn');
    await t.ensureVisible(find.byKey(const ValueKey('s67-save')));
    await t.tap(find.byKey(const ValueKey('s67-save')));
    await t.pumpAndSettle();
    expect(find.text('1 Lê Duẩn, Phường Sài Gòn, Thành phố Hồ Chí Minh'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('s65-send')));
    await t.pumpAndSettle();
    expect(api.sent!.deliveryAddress, '1 Lê Duẩn, Phường Sài Gòn, Thành phố Hồ Chí Minh · An · 0912345678');
  });
  testWidgets('187: a cart from a prescription bought for a member goes to that member', (t) async {
    final api = _Orders();
    String? checkedFor = 'unset';
    t.view.physicalSize = const Size(800, 1600);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    cart.clear();
    addTearDown(cart.clear);
    cart.add('rx:0', 'Thuốc từ toa', prescriptionId: 'rx', prescriptionLine: 0,
        forMemberId: 'm1', forMemberName: 'Mẹ');
    await t.pumpWidget(MaterialApp(
      routes: {'s66': (_) => const Text('S66 opened')},
      home: S65Cart(
        api: api,
        check: (names, patientId) async {
          checkedFor = patientId;
          return const MedicationCheck(risk: 'NONE');
        },
        members: () async => [(id: 'm1', name: 'Mẹ'), (id: 'm2', name: 'Bố')],
        addresses: FakeAddressBook()..items.add(home),
      ),
    ));
    await t.pumpAndSettle();
    expect(find.text('Theo toa: Mẹ'), findsOneWidget);
    expect(find.text('Bố'), findsNothing);
    await t.tap(find.byKey(const ValueKey('s65-send')));
    await t.pumpAndSettle();
    expect(checkedFor, 'm1');
    expect(api.sent!.toJson()['forMemberId'], 'm1');
  });
}
