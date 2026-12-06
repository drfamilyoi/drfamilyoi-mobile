import 'package:drfamilyoi_mobile_pharmacist/features/ai/medication_check.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/orders/order_api.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/orders/prescription_purchase.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/subscription/subscription_api.dart' show vnd;
import 'package:drfamilyoi_mobile_pharmacist/prototype/design.dart' show ClinicalIllustration, ShellCard;
import 'package:drfamilyoi_mobile_pharmacist/screens/orders/medicine_product_image.dart';
import 'package:drfamilyoi_mobile_pharmacist/screens/orders/s66_orders.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'order_api_test.dart' show orderJson, serverMatch;

class FakeOrders implements OrderApi {
  Order current;
  final calls = <String>[];
  int failMine = 0;
  List<Order>? listedOrders;
  FakeOrders(this.current);
  final listCalls = <(String?, String?)>[]; // status, before
  /// Có thì trang đầu trả `next` này, trang sau trả [nextPage].
  String? next;
  List<Order> nextPage = const [];
  @override
  Future<OrderPage> mine({String? status, String? before}) async {
    listCalls.add((status, before));
    if (failMine > 0) {
      failMine--;
      throw Exception('offline');
    }
    if (before != null) return OrderPage(nextPage);
    return OrderPage([for (final o in listedOrders ?? [current]) if (serverMatch(o, status)) o], next);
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
    return current = Order.fromJson({...orderJson('DELIVERED'), 'addedPlans': 1, 'scheduledPlans': 1});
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

Future<void> openDetail(WidgetTester t, FakeOrders api, {Future<void> Function()? resyncAlarms}) async {
  t.view.physicalSize = const Size(800, 1600);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await t.pumpWidget(MaterialApp(home: S66OrderDetail(orderId: 'o1', api: api, resyncAlarms: resyncAlarms ?? () async {})));
  await t.pumpAndSettle();
}

class _SentPrescriptions extends PrescriptionPurchaseApi {
  List<PrescriptionRequest> requests = [];

  @override
  Future<List<PrescriptionRequest>> list({required bool queue}) async => requests;
}

void main() {
  testWidgets('refreshes new prescriptions and their orders after returning from the shop', (t) async {
    final order = Order.fromJson({
      ...orderJson('AWAITING_PAYMENT'),
      'prescriptionId': 'rx1',
    });
    final orders = FakeOrders(order)..listedOrders = [];
    final prescriptions = _SentPrescriptions();
    await t.pumpWidget(MaterialApp(
      home: S66OrderList(api: orders, prescriptions: prescriptions),
      routes: {
        's63': (context) => Scaffold(
          body: TextButton(
            onPressed: () {
              prescriptions.requests = [
                PrescriptionRequest(
                  id: 'rx1',
                  createdAt: DateTime(2026, 12, 2),
                  status: 'REVIEWED',
                  drugCount: 3,
                ),
              ];
              orders.listedOrders = [order];
              Navigator.of(context).pop();
            },
            child: const Text('Quay về đơn thuốc'),
          ),
        ),
      },
    ));
    await t.pumpAndSettle();
    await t.tap(find.text('Toa đã gửi'));
    await t.pumpAndSettle();
    expect(find.text('Bạn chưa gửi toa nào.'), findsOneWidget);
    expect(find.byType(ClinicalIllustration), findsOneWidget);

    await t.tap(find.byKey(const ValueKey('s66-shop')));
    await t.pumpAndSettle();
    await t.tap(find.text('Quay về đơn thuốc'));
    await t.pumpAndSettle();
    expect(find.text('Đã có phản hồi'), findsOneWidget);
    expect(find.textContaining('3 dòng thuốc'), findsOneWidget);

    await t.tap(find.text('Đơn mua'));
    await t.pumpAndSettle();
    expect(find.text('DH000001'), findsOneWidget);
    expect(find.text('Mua theo toa'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('s66-order-o1')));
    await t.pumpAndSettle();
    expect(find.byType(S66OrderDetail), findsOneWidget);
  });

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

  testWidgets('DFOI-478: empty filter restores all orders', (t) async {
    await t.pumpWidget(MaterialApp(home: S66OrderList(api: FakeOrders(Order.fromJson(orderJson('AWAITING_PAYMENT'))))));
    await t.pumpAndSettle();
    final cancelled = find.widgetWithText(FilterChip, 'Đã huỷ');
    await t.ensureVisible(cancelled);
    await t.tap(cancelled);
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('s66-empty')), findsOneWidget);
    expect(find.byType(ClinicalIllustration), findsNothing);
    await t.tap(find.text('Xem tất cả đơn'));
    await t.pumpAndSettle();
    expect(find.text('DH000001'), findsOneWidget);
  });

  testWidgets('DFOI-472: a chip asks the server for its statuses; the footer loads the next page', (t) async {
    final api = FakeOrders(Order.fromJson(orderJson('PENDING')))
      ..next = 'cursor-1'
      ..nextPage = [Order.fromJson({...orderJson('PENDING'), 'id': 'o2', 'code': 'DH000002'})];
    await t.pumpWidget(MaterialApp(home: S66OrderList(api: api)));
    await t.pumpAndSettle();
    expect(api.listCalls, [(null, null)]);
    // Một đơn: footer đã ở trong màn, chưa cuộn nên PageContinuation hiện nút "Tải thêm".
    await t.tap(find.text('Tải thêm'));
    await t.pumpAndSettle();
    expect(api.listCalls.last, (null, 'cursor-1'));
    expect(find.text('DH000002'), findsOneWidget);
    final open = find.widgetWithText(FilterChip, 'Đang xử lý');
    await t.ensureVisible(open);
    await t.tap(open);
    await t.pumpAndSettle();
    expect(api.listCalls.last, ('PENDING,ACCEPTED,CANNOT_FULFIL', null));
    expect(find.text('DH000002'), findsNothing); // trang đầu của chip mới, không giữ trang cũ
  });

  testWidgets('list shows code, status and total', (t) async {
    await t.pumpWidget(MaterialApp(home: S66OrderList(api: FakeOrders(Order.fromJson(orderJson('AWAITING_PAYMENT'))))));
    await t.pumpAndSettle();
    expect(find.text('DH000001'), findsOneWidget);
    expect(find.text('Chờ thanh toán'), findsWidgets);
    final total = find.text(vnd(200000));
    expect(total, findsOneWidget);
    expect(t.widget<Text>(total).textAlign, TextAlign.end);
    expect(
      t.getRect(total).right,
      closeTo(t.getRect(find.byKey(const ValueKey('s66-order-o1'))).right - 14, 0.1),
    );
    // DFOI-476: the card is an InkWell inside ShellCard, so a tap shows a ripple.
    expect(find.descendant(of: find.byType(ShellCard), matching: find.byType(InkWell)), findsOneWidget);
  });

  testWidgets('order list fits a narrow screen with large text and opens the order', (t) async {
    final data = orderJson('AWAITING_PAYMENT');
    final order = Order.fromJson({
      ...data,
      'forMemberName': 'QA Thành Viên Một',
      'items': [
        ...data['items'] as List,
        {'id': 'i2', 'name': 'Vitamin C 500 mg', 'quantity': 3, 'unitPriceVnd': 30000},
      ],
    });
    t.view.physicalSize = const Size(320, 720);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(1.5)),
        child: child!,
      ),
      home: S66OrderList(api: FakeOrders(order)),
    ));
    await t.pumpAndSettle();
    expect(find.text('Mua cho QA Thành Viên Một'), findsOneWidget);
    expect(find.text('Tổng đơn'), findsOneWidget);
    expect(t.takeException(), isNull);
    await t.tap(find.byKey(const ValueKey('s66-order-o1')));
    await t.pumpAndSettle();
    expect(find.byType(S66OrderDetail), findsOneWidget);
    expect(find.text('Thời gian đặt'), findsOneWidget);
    expect(find.text('Thanh toán lúc'), findsNothing);
    expect(t.takeException(), isNull);
    final amount = find.text(vnd(100000));
    final fee = find.text(vnd(10000));
    final total = find.text(vnd(200000));
    final images = find.byType(MedicineProductImage);
    expect(t.widgetList<MedicineProductImage>(images).map((image) => image.size), [64, 64]);
    expect(t.getRect(amount).right, closeTo(t.getRect(find.byType(ShellCard)).right - 13, 0.1));
    for (final value in [amount, find.text(vnd(90000)), fee, total]) {
      expect(t.widget<Text>(value).textAlign, TextAlign.end);
      expect(t.getRect(value).right, closeTo(t.getRect(amount).right, 0.1));
    }
  });

  testWidgets('empty order list illustrates the next step and opens the shop', (t) async {
    final api = FakeOrders(Order.fromJson(orderJson('PENDING')))..listedOrders = [];
    await t.pumpWidget(MaterialApp(
      home: S66OrderList(api: api),
      routes: {'s63': (_) => const Scaffold(body: Text('Shop'))},
    ));
    await t.pumpAndSettle();
    expect(find.byType(ClinicalIllustration), findsOneWidget);
    expect(find.byType(FilterChip), findsNothing);
    await t.tap(find.text('Mua thuốc'));
    await t.pumpAndSettle();
    expect(find.text('Shop'), findsOneWidget);
  });

  testWidgets('AC2: shipping → "Đã nhận hàng" marks it delivered and re-arms alarms', (t) async {
    final api = FakeOrders(Order.fromJson(orderJson('SHIPPING')));
    var resynced = 0;
    await openDetail(t, api, resyncAlarms: () async => resynced++);
    await t.tap(find.byKey(const ValueKey('s66-received')));
    await t.pumpAndSettle();
    expect(api.calls, ['received']);
    expect(resynced, 1);
    expect(find.text('Đã giao'), findsOneWidget);
    expect(find.byKey(const ValueKey('s66-received')), findsNothing);
  });

  test('183: received toast says what reached the schedule', () {
    Order o(Map<String, dynamic> extra) => Order.fromJson({...orderJson('DELIVERED'), 'forMemberName': null, ...extra});
    expect(receivedToast(o({'addedPlans': 2, 'scheduledPlans': 2})), 'Đã thêm thuốc vào lịch uống.');
    expect(receivedToast(o({'addedPlans': 3, 'scheduledPlans': 1})),
        'Đã thêm thuốc vào lịch uống. 2 thuốc chưa có giờ uống: mở thuốc để đặt giờ.');
    expect(receivedToast(o({'addedPlans': 1, 'forMemberName': 'Bà Lan', 'scheduledPlans': 1})),
        'Đã thêm thuốc vào lịch uống của Bà Lan.');
    // DB trước 183: không có scheduledPlans.
    expect(receivedToast(o({'addedPlans': 1})), 'Đã thêm thuốc vào danh sách thuốc.');
    // 187: chủ nhóm mất quyền sửa thuốc của người được mua hộ trước khi nhận hàng.
    expect(receivedToast(o({'addedPlans': 0, 'scheduledPlans': 0, 'skippedMember': true, 'forMemberName': 'Bà Lan'})),
        'Đã nhận hàng. Bạn không còn quyền quản lý thuốc của Bà Lan nên thuốc chưa được thêm vào lịch của họ.');
  });

  testWidgets('AC3: a paid order has no cancel, only Khiếu nại', (t) async {
    await openDetail(t, FakeOrders(Order.fromJson(orderJson('SHIPPING'))));
    expect(find.byKey(const ValueKey('s66-cancel')), findsNothing);
    expect(find.byKey(const ValueKey('s66-complain')), findsOneWidget);
  });

  testWidgets('delivered order shows available timestamps and an actionable complaint button', (t) async {
    final api = FakeOrders(Order.fromJson({
      ...orderJson('DELIVERED'),
      'paidAt': '2026-11-24T04:00:00Z',
      'deliveredAt': '2026-11-24T05:00:00Z',
      'note': 'Gọi khi giao tới.',
    }));
    await t.pumpWidget(MaterialApp(
      home: S66OrderDetail(orderId: 'o1', api: api),
      routes: {'s42': (context) => Scaffold(body: Text('Phiên ${ModalRoute.of(context)?.settings.arguments}'))},
    ));
    await t.pumpAndSettle();
    expect(find.text('Thời gian đặt'), findsOneWidget);
    expect(find.text('Thanh toán lúc'), findsOneWidget);
    expect(find.text('Nhận hàng lúc'), findsOneWidget);
    expect(find.text('Gọi khi giao tới.'), findsOneWidget);
    final complaint = find.byKey(const ValueKey('s66-complain'));
    await t.scrollUntilVisible(complaint.hitTestable(), 150);
    final ink = t.widget<Ink>(find.descendant(of: complaint, matching: find.byType(Ink)));
    expect((ink.decoration as BoxDecoration).gradient, isA<LinearGradient>());
    await t.tap(find.text('Gửi khiếu nại'));
    await t.pumpAndSettle();
    expect(find.text('Phiên s1'), findsOneWidget);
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

  testWidgets('order detail loads item and substitute photos in one batch', (t) async {
    final api = FakeOrders(Order.fromJson(withSubstitute()));
    const itemUrl = 'https://example.invalid/paracetamol.webp';
    const substituteUrl = 'https://example.invalid/efferalgan.webp';
    final batches = <Set<String>>[];
    t.view.physicalSize = const Size(360, 1200);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(home: S66OrderDetail(
      orderId: 'o1',
      api: api,
      productImages: (ids) async {
        batches.add(ids.toSet());
        return {'d1': itemUrl, 'd2': substituteUrl};
      },
    )));
    await t.pumpAndSettle();
    expect(batches, [{'d1', 'd2'}]);
    final images = t.widgetList<MedicineProductImage>(find.byType(MedicineProductImage));
    expect(images.map((image) => image.url), containsAll([itemUrl, substituteUrl]));
  });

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

  testWidgets('DFOI-497: S66 shows the dosage and what the pharmacist changed before payment', (t) async {
    final api = FakeOrders(Order.fromJson({...orderJson('AWAITING_PAYMENT'), 'items': [
      {'id': 'i1', 'name': 'Amoxicillin', 'quantity': 1, 'unitPriceVnd': 50000, 'available': true,
       'rx': {'dose': 1, 'doseUnit': 'viên', 'days': 5},
       'rxOriginal': {'dose': 1, 'doseUnit': 'viên', 'days': 7},
       'rxReason': 'Toa ghi 5 ngày'},
    ]}));
    await openDetail(t, api);
    final change = find.text('Số ngày dùng: 7 ngày → 5 ngày');
    await t.ensureVisible(change);
    expect(change, findsOneWidget);
    expect(find.text('Lý do: Toa ghi 5 ngày'), findsOneWidget);
    expect(find.text('1 viên'), findsOneWidget);
  });
}
