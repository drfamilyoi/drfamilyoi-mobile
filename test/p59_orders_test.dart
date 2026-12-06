import 'package:drfamilyoi_mobile_pharmacist/features/auth/push_notification_service.dart'
    show foregroundTapPayload, isServerPushPayload, prescriptionPushDestination;
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/consultation_chat_widgets.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/orders/order_api.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/orders/prescription_purchase.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/orders/prescription_rx.dart';
import 'package:drfamilyoi_mobile_pharmacist/pharmacist/screens/orders.dart';
import 'package:drfamilyoi_mobile_pharmacist/pharmacist/screens/prescription_purchase.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;
import 'package:google_fonts/google_fonts.dart';

import 'order_api_test.dart' show orderJson, serverMatch;

class FakePharmacistOrders implements PharmacistOrderApi {
  Order current;
  final calls = <String>[];
  List<OrderPriceLine> lastLines = [];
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
    lastLines = lines;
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

class _FakePrescriptionInbox extends PrescriptionPurchaseApi {
  final _created = DateTime(2026, 11, 28, 13, 30);
  String? _note;
  int claims = 0;
  bool detailsUnavailable = false;
  bool visible = true;
  Object? inboxError;
  int? pendingCount;
  final photoRequests = <String>[];

  @override
  Future<List<PrescriptionRequest>> list({required bool queue}) async => [
    if (visible)
      PrescriptionRequest(
        id: 'rx1',
        createdAt: _created,
        status: _note != null
            ? 'REVIEWED'
            : claims == 0
            ? 'WAITING'
            : 'REVIEWING',
        imagePath: claims == 0 ? null : 'user/rx1',
        sessionId: claims == 0 ? null : 'rx-chat1',
        patientName: 'Nguyễn Thị Lan',
        drugCount: 3,
        lines: claims == 0
            ? []
            : const [PrescriptionLine(name: 'Thuốc nhận diện từ toa')],
        reviewNote: _note,
      ),
  ];

  @override
  Future<PrescriptionPurchaseInbox> inbox() async {
    if (inboxError case final error?) throw error;
    final items = await list(queue: true);
    final count = pendingCount;
    return count == null
        ? PrescriptionPurchaseInbox.fromList(items)
        : PrescriptionPurchaseInbox(items: items, pendingCount: count);
  }

  @override
  Future<void> claim(String id) async => claims++;

  @override
  Future<PrescriptionRequest> claimAndOpen(String id) async {
    await claim(id);
    if (detailsUnavailable) throw const PrescriptionClaimed();
    return (await list(queue: true)).single;
  }

  @override
  Future<String> photoUrl(String path) async {
    photoRequests.add(path);
    throw StateError('No network image in widget test');
  }

  @override
  Future<void> review(
    String id,
    List<PrescriptionReviewLine> lines,
    String note, {
    required int deliveryFeeVnd,
    String? counterAddress,
  }) async {
    submittedCounterAddress = counterAddress;
    submittedLines = lines;
    submittedDeliveryFee = deliveryFeeVnd;
    _note = note;
  }

  List<PrescriptionReviewLine> submittedLines = [];
  int? submittedDeliveryFee;
  String? submittedCounterAddress;
}

Future<void> _detail(WidgetTester t, FakePharmacistOrders api) async {
  GoogleFonts.config.allowRuntimeFetching = false;
  t.view.physicalSize = const Size(800, 1800);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await t.pumpWidget(MaterialApp(home: P59OrderDetail(orderId: 'o1', api: api, me: 'ph', openChat: (_, _) async {})));
  await t.pumpAndSettle();
}

Future<void> confirmDose(WidgetTester t, int index) async {
  final box = find.byKey(ValueKey('rx-confirm-$index'));
  await t.ensureVisible(box);
  await t.tap(box);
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
    await t.tap(find.byTooltip('Lọc theo trạng thái'));
    await t.pumpAndSettle();
    await t.tap(find.text('Đã giao'));
    await t.pumpAndSettle();
    expect(find.text('DH000001'), findsNothing);
  });

  testWidgets('DFOI-472: each status asks the server; "Đã huỷ" includes orders that left me', (t) async {
    GoogleFonts.config.allowRuntimeFetching = false;
    final api = FakePharmacistOrders(Order.fromJson(orderJson('PENDING', pharmacist: 'other')));
    await t.pumpWidget(MaterialApp(home: P59Orders(api: api, me: 'ph')));
    await t.pumpAndSettle();
    expect(api.statusCalls, ['PENDING']);
    expect(find.text('DH000001'), findsNothing);
    await t.tap(find.byTooltip('Lọc theo trạng thái'));
    await t.pumpAndSettle();
    await t.tap(find.text('Đã huỷ'));
    await t.pumpAndSettle();
    expect(api.statusCalls.last, 'CANCELLED,CANNOT_FULFIL,GONE');
    expect(find.text('Đã chuyển đi'), findsOneWidget);
  });

  test('new prescription notification opens the pharmacist inbox with its target', () {
    final payload = foregroundTapPayload({
      'type': prescriptionPurchaseNewPush,
      'prescriptionId': 'rx1',
      'recipientId': 'ph',
    });
    expect(isServerPushPayload(payload), isTrue);
    expect(prescriptionPushDestination(payload),
        (pharmacist: true, route: prescriptionPurchaseInboxRoute, bookingId: 'rx1'));
    expect(prescriptionPushDestination('$prescriptionPurchaseNewPush:rx1:'), isNull);
    final reviewed = foregroundTapPayload({
      'type': prescriptionPurchaseReviewedPush,
      'prescriptionId': 'rx1',
      'recipientId': 'patient',
    });
    expect(isServerPushPayload(reviewed), isTrue);
    expect(prescriptionPushDestination(reviewed),
        (pharmacist: false, route: prescriptionPurchaseResultRoute, bookingId: 'rx1'));
  });

  testWidgets(
    'targeted inbox shows sender and number of lines before accepting',
    (t) async {
      GoogleFonts.config.allowRuntimeFetching = false;
      final api = _FakePrescriptionInbox()..visible = false;
      await t.pumpWidget(
        MaterialApp(
          home: P59Orders(
            api: FakePharmacistOrders(Order.fromJson(orderJson('PENDING'))),
            me: 'ph',
            prescriptionApi: api,
            prescriptions: true,
            highlightedPrescription: 'rx1',
          ),
        ),
      );
      await t.pumpAndSettle();
      api.visible = true;
      prescriptionPurchasePushes.value = 'rx1';
      await t.pumpAndSettle();
      expect(find.text('Nguyễn Thị Lan'), findsOneWidget);
      expect(find.text('3 dòng thuốc trong toa'), findsOneWidget);
      expect(api.claims, 0);
      expect(api.photoRequests, isEmpty);
      prescriptionPurchasePushes.value = null;
    },
  );

  testWidgets('pending prescription badge appears in the purchases tab and refreshes on push', (t) async {
    GoogleFonts.config.allowRuntimeFetching = false;
    final api = _FakePrescriptionInbox()..pendingCount = 103;
    await t.pumpWidget(MaterialApp(home: P59Orders(
      api: FakePharmacistOrders(Order.fromJson(orderJson('PENDING'))),
      me: 'ph', prescriptionApi: api,
    )));
    await t.pumpAndSettle();
    expect(find.text('DH000001'), findsOneWidget);
    expect(find.text('99+'), findsOneWidget);

    api.pendingCount = 2;
    prescriptionPurchasePushes.value = 'rx2';
    await t.pumpAndSettle();
    expect(find.widgetWithText(Badge, '2'), findsOneWidget);
    expect(find.text('99+'), findsNothing);

    api.pendingCount = 0;
    prescriptionPurchasePushes.value = 'rx3';
    await t.pumpAndSettle();
    expect(find.byType(Badge), findsNothing);
    prescriptionPurchasePushes.value = null;
  });

  test('missing prescription chat column identifies migration 146', () {
    expect(
      prescriptionInboxError(const PostgrestException(
        code: '42703', message: 'column r.session_id does not exist',
      )),
      contains('migration 146'),
    );
  });

  testWidgets('unavailable prescription RPC explains the server error and keeps retry', (t) async {
    GoogleFonts.config.allowRuntimeFetching = false;
    final api = _FakePrescriptionInbox()
      ..inboxError = const PostgrestException(code: 'PGRST202', message: 'RPC not installed');
    await t.pumpWidget(MaterialApp(home: P59Orders(
      api: FakePharmacistOrders(Order.fromJson(orderJson('PENDING'))),
      me: 'ph', prescriptionApi: api, prescriptions: true,
    )));
    await t.pumpAndSettle();
    expect(find.text('Máy chủ chưa cập nhật đầy đủ chức năng tư vấn toa thuốc.'), findsOneWidget);
    expect(find.byType(Badge), findsNothing);

    api.inboxError = null;
    await t.tap(find.text('Thử lại'));
    await t.pumpAndSettle();
    expect(find.widgetWithText(Badge, '1'), findsOneWidget);
  });

  testWidgets('empty prescription inbox explains shift eligibility and can refresh', (t) async {
    GoogleFonts.config.allowRuntimeFetching = false;
    final api = _FakePrescriptionInbox()..visible = false;
    await t.pumpWidget(MaterialApp(home: P59Orders(
      api: FakePharmacistOrders(Order.fromJson(orderJson('PENDING'))),
      me: 'ph',
      prescriptionApi: api,
    )));
    await t.pumpAndSettle();
    await t.tap(find.text('Toa cần tư vấn'));
    await t.pumpAndSettle();
    expect(find.text('Chưa có toa cần tư vấn.'), findsOneWidget);
    expect(find.textContaining('Trong ca'), findsOneWidget);

      api.visible = true;
      await t.tap(find.text('Làm mới'));
      await t.pumpAndSettle();
      expect(find.text('Xem chi tiết'), findsOneWidget);
    },
  );

  testWidgets('receives and reviews a prescription in the existing order inbox', (t) async {
    final prescriptionApi = _FakePrescriptionInbox();
    final openedChats = <String?>[];
    final orderApi = FakePharmacistOrders(Order.fromJson(orderJson('PENDING')));
    t.view.physicalSize = const Size(420, 1000);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(home: P59Orders(
      api: orderApi, me: 'ph', prescriptionApi: prescriptionApi,
      openPrescriptionChat: (context, sessionId, prescription) async {
        openedChats.add(sessionId);
        await Navigator.of(context).push(MaterialPageRoute<void>(
          builder: (_) => Scaffold(
            appBar: AppBar(),
            body: ConsultationPrescriptionTabs(
              chat: const Text('Phòng chat tư vấn'),
              prescription: prescription,
            ),
          ),
        ));
      },
    )));
    await t.pumpAndSettle();

    await t.tap(find.text('Toa cần tư vấn'));
    await t.pumpAndSettle();
    expect(find.text('Đơn thuốc'), findsOneWidget);
    expect(find.byType(P59Orders).hitTestable(), findsOneWidget);
    expect(find.text('DH000001'), findsNothing);
    expect(prescriptionApi.photoRequests, isEmpty);

      expect(find.text('Nguyễn Thị Lan'), findsOneWidget);
      await t.tap(find.text('Xem chi tiết'));
      await t.pumpAndSettle();
      expect(find.text('Chi tiết toa thuốc'), findsOneWidget);
      expect(prescriptionApi.claims, 0);
      expect(prescriptionApi.photoRequests, isEmpty);
      expect(openedChats, isEmpty);
      await t.tap(find.text('Nhận tư vấn'));
      await t.pumpAndSettle();
      expect(prescriptionApi.claims, 1);
      expect(openedChats, ['rx-chat1']);
      expect(find.text('Phòng chat tư vấn'), findsOneWidget);
      expect(prescriptionApi.photoRequests, isEmpty);
      await t.tap(find.text('Toa thuốc'));
      await t.pumpAndSettle();
      expect(find.text('Phòng chat tư vấn').hitTestable(), findsNothing);
      expect(prescriptionApi.photoRequests, ['user/rx1']);
      expect(find.text('Thuốc nhận diện từ toa'), findsOneWidget);
      await t.enterText(find.byType(TextField), 'Vui lòng gửi ảnh rõ hơn.');
      await t.tap(find.text('Trò chuyện'));
      await t.pumpAndSettle();
      await t.tap(find.text('Toa thuốc'));
      await t.pumpAndSettle();
      expect(find.text('Vui lòng gửi ảnh rõ hơn.'), findsOneWidget);
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(find.text('Bỏ phần đã nhập?'), findsOneWidget);
      await t.tap(find.text('Ở lại'));
      await t.pumpAndSettle();
      expect(find.text('Vui lòng gửi ảnh rõ hơn.'), findsOneWidget);
      expect(find.text('Chọn thuốc từ dược thư'), findsNothing);
      await t.tap(find.text('Mua online'));
      await t.pumpAndSettle();
      await t.tap(find.text('Gửi kết quả'));
      await t.pumpAndSettle();
      expect(prescriptionApi.submittedLines, isEmpty);
      expect(find.text('Chọn đơn vị thuốc.'), findsOneWidget);
      final units = find.byKey(const ValueKey('rx-quote-packaging-0'));
      await t.ensureVisible(units);
      await t.tap(units);
      await t.pumpAndSettle();
      // 186: chỉ quy cách đếm theo liều.
      expect(find.text('Vỉ'), findsNothing);
      expect(find.text('Hộp'), findsNothing);
      await t.tap(find.text('Viên').last);
      await t.pumpAndSettle();
      await t.enterText(
        find.byKey(const ValueKey('rx-quote-price-0')),
        '25000',
      );
      await t.enterText(
        find.byKey(const ValueKey('rx-quote-delivery')),
        '10000',
      );
      await confirmDose(t, 0);
      await t.tap(find.text('Gửi kết quả'));
      await t.pumpAndSettle();
      expect(find.text('Kiểm tra lại với đơn thuốc'), findsOneWidget);
      expect(find.textContaining('so với ảnh đơn thuốc'), findsOneWidget);
      expect(prescriptionApi.submittedLines, isEmpty);
      await t.tap(find.text('Chỉnh sửa'));
      await t.pumpAndSettle();
      expect(find.text('25000'), findsOneWidget);
      await t.tap(find.text('Gửi kết quả'));
      await t.pumpAndSettle();
      await t.tap(find.text('Gửi kết quả và kết thúc tư vấn'));
      await t.pumpAndSettle();
      expect(prescriptionApi.submittedLines.single.unitPriceVnd, 25000);
      expect(prescriptionApi.submittedLines.single.packaging, 'Viên');
      expect(prescriptionApi.submittedLines.single.rxConfirmed, isTrue);
      expect(prescriptionApi.submittedDeliveryFee, 10000);

    expect(find.text('Đã phản hồi'), findsOneWidget);
    await t.tap(find.text('Đơn mua thuốc'));
    await t.pumpAndSettle();
    expect(find.text('DH000001'), findsOneWidget);
    expect(orderApi.calls, isEmpty);
  });

  testWidgets('a claimed prescription can be reopened after loading its details failed', (t) async {
    final api = _FakePrescriptionInbox()..detailsUnavailable = true;
    final opened = <String?>[];
    await t.pumpWidget(MaterialApp(home: P59Orders(
      api: FakePharmacistOrders(Order.fromJson(orderJson('PENDING'))),
      me: 'ph',
      prescriptions: true,
      prescriptionApi: api,
      openPrescriptionChat: (_, id, _) async => opened.add(id),
    )));
    await t.pumpAndSettle();
    await t.tap(find.text('Xem chi tiết'));
    await t.pumpAndSettle();
    await t.tap(find.text('Nhận tư vấn'));
    await t.pumpAndSettle();
    expect(find.text('Đã nhận toa. Mở mục Đang xử lý để tiếp tục.'), findsOneWidget);
    expect(find.text('Đang xử lý'), findsOneWidget);
    await t.tap(find.text('Xem chi tiết'));
    await t.pumpAndSettle();
    await t.tap(find.text('Mở phiên tư vấn'));
    await t.pumpAndSettle();
    expect(opened, ['rx-chat1']);
    expect(api.claims, 1);
  });

  testWidgets('prescription review fits large text and keeps send visible', (t) async {
    GoogleFonts.config.allowRuntimeFetching = false;
    t.view.physicalSize = const Size(320, 680);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(1.5)),
        child: child!,
      ),
      home: Scaffold(body: PrescriptionReviewDetail(
        request: PrescriptionRequest(
          id: 'review', status: 'REVIEWING', createdAt: DateTime(2026, 11, 28),
          lines: const [
            PrescriptionLine(name: 'Tên thuốc dài có ghi cả hàm lượng và cách dùng'),
            PrescriptionLine(name: 'Thuốc tại quầy', classification: 'ETC'),
          ],
        ),
        api: _FakePrescriptionInbox(),
      )),
    ));
    await t.pumpAndSettle();
    final online = find.text('Mua online');
    await t.ensureVisible(online);
    await t.tap(online);
    await t.pumpAndSettle();
    final price = find.byKey(const ValueKey('rx-quote-price-0'));
    await t.ensureVisible(price);
    await t.pumpAndSettle();

    expect(price.hitTestable(), findsOneWidget);
    expect(find.text('Gửi kết quả').hitTestable(), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('a pending route builder can use the previous review constructor', (t) async {
    final api = _FakePrescriptionInbox();
    final request = (await api.list(queue: true)).single;
    await t.pumpWidget(MaterialApp(home: PrescriptionReviewDetail(
      request: request,
      api: api,
      openChat: (_, _) async {},
      openChatOnEntry: true,
    )));
    await t.pumpAndSettle();

    expect(find.text('Kiểm tra toa thuốc'), findsOneWidget);
    expect(find.byTooltip('Mở phiên tư vấn'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('order detail keeps its primary action visible with large text', (t) async {
    GoogleFonts.config.allowRuntimeFetching = false;
    t.view.physicalSize = const Size(320, 690);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    for (final (status, action) in [('PENDING', 'accept'), ('ACCEPTED', 'price')]) {
      final api = FakePharmacistOrders(Order.fromJson(orderJson(status)));
      await t.pumpWidget(MaterialApp(
        key: ValueKey(status),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(1.6)),
          child: child!,
        ),
        home: P59OrderDetail(orderId: 'o1', api: api, me: 'ph', openChat: (_, _) async {}),
      ));
      await t.pumpAndSettle();
      expect(find.byKey(ValueKey('p59-$action')).hitTestable(), findsOneWidget);
      expect(find.textContaining('Đặt lúc'), findsOneWidget);
      expect(t.takeException(), isNull);
    }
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

  testWidgets(
    'counter result requires a pharmacy address and sends the selected unit',
    (t) async {
      final api = _FakePrescriptionInbox();
      t.view.physicalSize = const Size(360, 800);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => Scaffold(
                      body: PrescriptionReviewDetail(
                        request: PrescriptionRequest(
                          id: 'rx-counter',
                          status: 'REVIEWING',
                          createdAt: DateTime(2026, 11, 28),
                          lines: const [
                            PrescriptionLine(
                              name: 'Thuốc trong toa',
                              classification: 'ETC',
                            ),
                          ],
                        ),
                        api: api,
                      ),
                    ),
                  ),
                ),
                child: const Text('Mở toa'),
              ),
            ),
          ),
        ),
      );
      await t.tap(find.text('Mở toa'));
      await t.pumpAndSettle();
      final units = find.byKey(const ValueKey('rx-quote-packaging-0'));
      await t.tap(units);
      await t.pumpAndSettle();
      await t.tap(find.text('Gói').last);
      await t.pumpAndSettle();
      await confirmDose(t, 0);

      await t.tap(find.text('Gửi kết quả'));
      await t.pumpAndSettle();
      expect(find.text('Nhập địa chỉ nhà thuốc.'), findsOneWidget);
      expect(api.submittedLines, isEmpty);

      await t.enterText(
        find.byKey(const ValueKey('rx-counter-address')),
        ' 12 Nguyễn Trãi, TP.HCM ',
      );
      await t.tap(find.text('Gửi kết quả'));
      await t.pumpAndSettle();
      expect(find.textContaining('Địa chỉ nhà thuốc: 12 Nguyễn Trãi, TP.HCM'), findsOneWidget);
      await t.tap(find.text('Gửi kết quả và kết thúc tư vấn'));
      await t.pumpAndSettle();
      expect(api.submittedCounterAddress, '12 Nguyễn Trãi, TP.HCM');
      expect(api.submittedLines.single.packaging, 'Gói');
      expect(api.submittedLines.single.unitPriceVnd, isNull);
    },
  );

  testWidgets('AC2: p60 sends the typed price and fee', (t) async {
    final api = FakePharmacistOrders(Order.fromJson({...orderJson('ACCEPTED'),
      'items': [{'id': 'i1', 'name': 'Paracetamol 500mg', 'quantity': 2, 'packaging': 'Hộp 10 vỉ', 'available': true}]}));
    GoogleFonts.config.allowRuntimeFetching = false;
    t.view.physicalSize = const Size(800, 1800);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(home: P60PriceOrder(order: api.current, api: api)));
    await t.pumpAndSettle();
    expect(find.text('DH000001'), findsOneWidget);
    expect(find.text('Khách đặt 2'), findsOneWidget);
    expect(find.text('Hộp 10 vỉ'), findsOneWidget);
    expect(find.text('Giá cho một đơn vị theo quy cách trên'), findsOneWidget);
    await t.enterText(find.byKey(const ValueKey('p60-price-i1')), '50000');
    await t.enterText(find.byKey(const ValueKey('p60-fee')), '10000');
    await t.tap(find.byKey(const ValueKey('p60-submit')));
    await t.pumpAndSettle();
    expect(api.calls, ['price:i1=50000:10000']);
  });

  testWidgets('DFOI-498: p60 rejects a delivery fee above 100.000 ₫', (t) async {
    final api = FakePharmacistOrders(Order.fromJson({...orderJson('ACCEPTED'),
      'items': [{'id': 'i1', 'name': 'Paracetamol 500mg', 'quantity': 2, 'available': true}]}));
    GoogleFonts.config.allowRuntimeFetching = false;
    t.view.physicalSize = const Size(800, 1800);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(home: P60PriceOrder(order: api.current, api: api)));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const ValueKey('p60-price-i1')), '50000');
    await t.enterText(find.byKey(const ValueKey('p60-fee')), '100001');
    await t.tap(find.byKey(const ValueKey('p60-submit')));
    await t.pumpAndSettle();
    expect(find.text('Nhập phí giao hàng từ 0 đến 100.000 ₫.'), findsOneWidget);
    expect(api.calls, isEmpty);

    await t.enterText(find.byKey(const ValueKey('p60-fee')), '100000');
    await t.tap(find.byKey(const ValueKey('p60-submit')));
    await t.pumpAndSettle();
    expect(api.calls, ['price:i1=50000:100000']);
  });

  testWidgets('DFOI-496: review shows each prescription field and the OCR doubt', (t) async {
    GoogleFonts.config.allowRuntimeFetching = false;
    t.view.physicalSize = const Size(800, 1800);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(home: Scaffold(body: PrescriptionReviewDetail(
      request: PrescriptionRequest(
        id: 'review', status: 'REVIEWING', createdAt: DateTime(2026, 12, 4),
        lines: const [
          PrescriptionLine(name: 'Amoxicillin 500mg',
              rx: Rx(dose: 1, doseUnit: 'viên', timesPerDay: 3, days: 7, uncertain: true)),
          PrescriptionLine(name: 'Toa cũ', details: 'Ngày 2 viên'),
        ],
      ),
      api: _FakePrescriptionInbox(),
    ))));
    await t.pumpAndSettle();
    expect(find.text('Số lần mỗi ngày'), findsOneWidget);
    expect(find.text('3 lần'), findsOneWidget);
    expect(find.byKey(const ValueKey('rx-uncertain')), findsOneWidget);
    expect(find.text('Ngày 2 viên'), findsOneWidget);
  });

  Future<_FakePrescriptionInbox> pumpReview(WidgetTester t, List<PrescriptionLine> lines) async {
    GoogleFonts.config.allowRuntimeFetching = false;
    t.view.physicalSize = const Size(800, 2400);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final api = _FakePrescriptionInbox();
    // The screen pops itself after sending, so it sits on top of a base route.
    await t.pumpWidget(MaterialApp(home: Builder(builder: (context) => TextButton(
      onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => Scaffold(
        body: PrescriptionReviewDetail(
          request: PrescriptionRequest(id: 'review', status: 'REVIEWING', createdAt: DateTime(2026, 12, 4), lines: lines),
          api: api,
        ),
      ))),
      child: const Text('open review'),
    ))));
    await t.tap(find.text('open review'));
    await t.pumpAndSettle();
    return api;
  }

  Future<void> send(WidgetTester t) async {
    await t.ensureVisible(find.text('Gửi kết quả'));
    await t.tap(find.text('Gửi kết quả'));
    await t.pumpAndSettle();
  }

  testWidgets('DFOI-497: "Không bán" needs a note and sends NONE without a unit', (t) async {
    final api = await pumpReview(t, const [PrescriptionLine(name: 'Thuốc mờ')]);
    await t.tap(find.text('Không bán'));
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('rx-quote-packaging-0')), findsNothing);
    await send(t);
    expect(find.text('Ghi lý do không bán cho người dùng.'), findsOneWidget);
    await t.enterText(find.byKey(const ValueKey('rx-note')), 'Toa mờ, mang toa ra quầy.');
    await send(t);
    await t.tap(find.text('Gửi kết quả và kết thúc tư vấn'));
    await t.pumpAndSettle();
    expect(api.submittedLines.single.classification, 'NONE');
    expect(api.submittedLines.single.packaging, isNull);
  });

  testWidgets('DFOI-497: a counter-only line offers counter or not sold, never online', (t) async {
    await pumpReview(t, const [PrescriptionLine(name: 'Thuốc kê đơn', classification: 'ETC')]);
    expect(find.text('Mua online'), findsNothing);
    expect(find.text('Mua tại quầy'), findsOneWidget);
    expect(find.text('Không bán'), findsOneWidget);
  });

  testWidgets('184: the review needs each dosage confirmed against the prescription', (t) async {
    final api = await pumpReview(t, const [
      PrescriptionLine(name: 'Amoxicillin 500mg', classification: 'ETC', packaging: 'Viên',
          rx: Rx(dose: 1, doseUnit: 'viên', timesPerDay: 3, days: 7)),
    ]);
    expect(find.text('7 ngày'), findsOneWidget);
    await t.enterText(find.byKey(const ValueKey('rx-counter-address')), '12 Nguyễn Trãi');
    await send(t);
    expect(find.text('Đối chiếu liều với ảnh toa rồi đánh dấu xác nhận.'), findsOneWidget);
    expect(api.submittedLines, isEmpty);
    await confirmDose(t, 0);
    await send(t);
    expect(find.textContaining('(đã sửa theo toa)'), findsNothing);
    await t.tap(find.text('Gửi kết quả và kết thúc tư vấn'));
    await t.pumpAndSettle();
    expect(api.submittedLines.single.rxConfirmed, isTrue);
    expect(api.submittedLines.single.rx, isNull);
  });

  testWidgets('184: the pharmacist corrects a misread dosage without a reason', (t) async {
    final api = await pumpReview(t, const [
      PrescriptionLine(name: 'Amoxicillin 500mg', classification: 'ETC', packaging: 'Viên',
          rx: Rx(dose: 1, doseUnit: 'viên', timesPerDay: 3, days: 7)),
    ]);
    await t.tap(find.byKey(const ValueKey('rx-edit-0')));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const ValueKey('rx-review-0-dose')), '2');
    expect(find.textContaining('Lý do'), findsNothing);
    await t.enterText(find.byKey(const ValueKey('rx-counter-address')), '12 Nguyễn Trãi');
    await confirmDose(t, 0);
    await send(t);
    expect(find.textContaining('(đã sửa theo toa)'), findsOneWidget);
    await t.tap(find.text('Gửi kết quả và kết thúc tư vấn'));
    await t.pumpAndSettle();
    expect(api.submittedLines.single.rx?.dose, 2);
    expect(api.submittedLines.single.rx?.days, 7);
    expect(api.submittedLines.single.rxConfirmed, isTrue);
  });

  testWidgets('183: p60 shows the prescription dosage read-only and prices without it', (t) async {
    final api = FakePharmacistOrders(Order.fromJson({...orderJson('ACCEPTED', method: 'PICKUP'),
      'items': [{'id': 'i1', 'name': 'Amoxicillin', 'quantity': 1, 'available': true, 'prescriptionLine': 0,
                 'packaging': 'Viên', 'rx': {'dose': 1, 'doseUnit': 'viên', 'days': 7}}]}));
    GoogleFonts.config.allowRuntimeFetching = false;
    t.view.physicalSize = const Size(800, 2400);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(home: P60PriceOrder(order: api.current, api: api)));
    await t.pumpAndSettle();
    expect(find.text('7 ngày'), findsOneWidget);
    expect(find.byKey(const ValueKey('p60-rx-edit-i1')), findsNothing);
    expect(find.textContaining('Liều theo toa, không chỉnh được'), findsOneWidget);
    await t.enterText(find.byKey(const ValueKey('p60-price-i1')), '50000');
    await t.tap(find.byKey(const ValueKey('p60-submit')));
    await t.pumpAndSettle();
    expect(api.lastLines.single.unitPriceVnd, 50000);
  });

  testWidgets('183: p60 offers no dosage entry for a cart item', (t) async {
    final api = FakePharmacistOrders(Order.fromJson({...orderJson('ACCEPTED', method: 'PICKUP'),
      'items': [{'id': 'i1', 'name': 'Paracetamol 500mg', 'quantity': 2, 'available': true}]}));
    GoogleFonts.config.allowRuntimeFetching = false;
    t.view.physicalSize = const Size(800, 2400);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(home: P60PriceOrder(order: api.current, api: api)));
    await t.pumpAndSettle();
    expect(find.text('Thêm liều dùng'), findsNothing);
    expect(find.byKey(const ValueKey('p60-rx-edit-i1')), findsNothing);
  });
  testWidgets('187: the pharmacist sees who the medicine is for; a cancelled request is read-only', (t) async {
    GoogleFonts.config.allowRuntimeFetching = false;
    await t.pumpWidget(MaterialApp(
      home: Scaffold(body: PrescriptionReviewDetail(
        request: PrescriptionRequest(
          id: 'cancelled', status: 'CANCELLED', createdAt: DateTime(2026, 12, 6),
          forMemberName: 'Mẹ',
          lines: const [PrescriptionLine(name: 'Paracetamol 500mg')],
        ),
        api: _FakePrescriptionInbox(),
      )),
    ));
    await t.pumpAndSettle();
    expect(find.text('Người dùng thuốc: Mẹ (mua hộ)'), findsOneWidget);
    expect(find.text('Đã huỷ'), findsOneWidget);
    expect(find.text('Trả toa về hàng đợi'), findsNothing);
    expect(find.text('Gửi kết quả'), findsNothing);
  });
}
