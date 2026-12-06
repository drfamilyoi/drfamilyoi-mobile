import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:drfamilyoi_mobile_pharmacist/features/auth/push_notification_service.dart'
    show prescriptionPushDestination, serverPushPayload;
import 'package:drfamilyoi_mobile_pharmacist/features/notifications/inbox.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/orders/cart.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/orders/prescription_purchase.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/orders/prescription_rx.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/rx/ocr_service.dart';
import 'package:drfamilyoi_mobile_pharmacist/screens/orders/prescription_purchase.dart';
import 'package:drfamilyoi_mobile_pharmacist/prototype/design.dart'
    show scaffoldMessengerKey;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;

class _TestPhoto extends XFile {
  _TestPhoto() : super('assets/images/drug_dictionary_still_life.png');

  static final _bytes = Uint8List.fromList([137, 80, 78, 71, 13, 10, 26, 10]);

  @override
  Future<int> length() async => _bytes.length;

  @override
  Stream<Uint8List> openRead([int? start, int? end]) =>
      Stream.value(_bytes.sublist(start ?? 0, end));

  @override
  Future<Uint8List> readAsBytes() async => _bytes;
}

class _PrescriptionApi extends PrescriptionPurchaseApi {
  _PrescriptionApi({this.reviewed = true, this.sessionId});

  final bool reviewed;
  final String? sessionId;
  List<PrescriptionLine>? submitted;
  String? submittedFor;

  @override
  Future<void> upload(String id, Uint8List bytes, String contentType) async {}

  @override
  Future<void> submit(String id, List<PrescriptionLine> lines, {String? forMemberId}) async {
    submitted = lines;
    submittedFor = forMemberId;
  }

  @override
  Future<List<PurchasePharmacy>> pharmacies() async => [
    (name: 'Nhà thuốc đối tác', address: 'Địa chỉ nhà thuốc'),
  ];

  @override
  Future<List<PrescriptionRequest>> list({required bool queue}) async => [
    PrescriptionRequest(
      id: 'prescription',
      createdAt: DateTime(2026, 11, 28, 10),
      status: reviewed ? 'REVIEWED' : 'REVIEWING',
      sessionId: sessionId,
      quoteDeliveryFeeVnd: 12000,
      counterAddress: '12 Nguyễn Trãi, TP.HCM',
      lines: const [
        PrescriptionLine(
          name: 'Thuốc đọc từ toa',
          productName: 'Thuốc OTC đã xác nhận',
          classification: 'OTC',
          packaging: 'Hộp 10 viên',
          unitPriceVnd: 25000,
          rx: Rx(dose: 1, doseUnit: 'viên', days: 5, uncertain: true),
          rxOriginal: Rx(dose: 1, doseUnit: 'viên', days: 7),
          rxReason: 'Toa ghi 5 ngày',
        ),
        PrescriptionLine(
          name: 'Thuốc ETC đã xác nhận',
          drugId: 'etc',
          classification: 'ETC',
          packaging: 'Hộp',
        ),
        PrescriptionLine(name: 'Tên thuốc bị mờ'),
      ],
      reviewNote: 'Vui lòng gửi ảnh rõ hơn cho dòng cuối.',
    ),
  ];
}

/// The pharmacist answers on the server while the screen is open, and no push arrives.
class _AnsweredLaterApi extends _PrescriptionApi {
  bool answered = false;
  int lists = 0;

  @override
  Future<List<PrescriptionRequest>> list({required bool queue}) {
    lists++;
    return _PrescriptionApi(reviewed: answered).list(queue: queue);
  }
}

class _UnconfirmedSubmitApi extends _PrescriptionApi {
  String? storedId;

  @override
  Future<void> submit(String id, List<PrescriptionLine> lines, {String? forMemberId}) async {
    storedId = id;
    throw StateError('Response lost');
  }

  @override
  Future<List<PrescriptionRequest>> list({required bool queue}) async => [
    if (storedId case final id?)
      PrescriptionRequest(
        id: id,
        status: 'WAITING',
        createdAt: DateTime(2026, 12, 2),
      ),
  ];
}

class _CancelApi extends _PrescriptionApi {
  _CancelApi() : super(reviewed: false);
  String? cancelledId;

  @override
  Future<void> cancel(String id) async => cancelledId = id;

  @override
  Future<List<PrescriptionRequest>> list({required bool queue}) async => [
    PrescriptionRequest(
      id: 'prescription',
      createdAt: DateTime(2026, 12, 6, 9),
      status: cancelledId == null ? 'WAITING' : 'CANCELLED',
      forMemberId: 'm1',
      forMemberName: 'Mẹ',
    ),
  ];
}

OcrResult _scanResult(String name) => OcrResult(
  drugs: [
    OcrDrug(
      name: name,
      dosage: '1 viên',
      instructions: '',
      confidence: 1,
      isLowConfidence: false,
    ),
  ],
  sourceInfo: '',
  rawText: '',
);

void main() {
  test(
    'a stored result and its push both open the same patient prescription',
    () {
      const payload = {'prescriptionId': 'rx-1', 'recipientId': 'patient-1'};
      final item = InboxItem.fromRow({
        'id': 'notification-1',
        'category': 'GENERAL',
        'type': prescriptionPurchaseReviewedPush,
        'title': 'Đã có kết quả tư vấn toa',
        'body': 'Mở toa để xem kết quả',
        'created_at': '2026-12-02T03:00:00Z',
        'data': payload,
      });
      final inbox = prescriptionPushDestination(serverPushPayload(item.data));
      final push = prescriptionPushDestination(
        serverPushPayload({
          ...payload,
          'type': prescriptionPurchaseReviewedPush,
        }),
      );
      expect(inbox, push);
      expect(inbox, (
        pharmacist: false,
        route: prescriptionPurchaseResultRoute,
        bookingId: 'rx-1',
      ));
    },
  );

  GoogleFonts.config.allowRuntimeFetching = false;

  testWidgets('tapping the original photo opens the full-screen zoom viewer', (
    tester,
  ) async {
    final image = MemoryImage(
      base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+jR1sAAAAASUVORK5CYII=',
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: PrescriptionPhoto(image: image, fullScreen: true)),
      ),
    );
    await tester.tap(find.byType(Image));
    await tester.pumpAndSettle();
    expect(find.text('Ảnh toa gốc'), findsOneWidget);
    expect(find.byType(InteractiveViewer), findsOneWidget);
    expect(find.byType(Dialog), findsNothing);
    await tester.tap(find.byType(CloseButton));
    await tester.pumpAndSettle();
    expect(find.text('Ảnh toa gốc'), findsNothing);
  });

  testWidgets('DFOI-488: the list catches a result without a push', (tester) async {
    final api = _AnsweredLaterApi();
    await tester.pumpWidget(MaterialApp(home: PrescriptionRequestsPage(api: api)));
    await tester.pumpAndSettle();
    api.answered = true;
    await tester.pump(resultPollInterval);
    await tester.pumpAndSettle();
    expect(find.text('Đã có phản hồi'), findsOneWidget);
  });

  testWidgets('DFOI-488: a result shows up without a push, list and open request', (tester) async {
    final api = _AnsweredLaterApi();
    await tester.pumpWidget(MaterialApp(home: PrescriptionRequestsPage(api: api)));
    await tester.pumpAndSettle();
    expect(find.text('Dược sĩ đang xem'), findsOneWidget);

    // Open the waiting request, then the pharmacist answers.
    await tester.tap(find.text('Dược sĩ đang xem'));
    await tester.pumpAndSettle();
    expect(find.text('Thêm vào giỏ'), findsNothing);
    api.answered = true;
    await tester.pump(resultPollInterval);
    await tester.pumpAndSettle();
    expect(find.text('Thêm vào giỏ'), findsOneWidget);

    // Back on the list: it caught up too, and stops asking once nothing waits.
    tester.state<NavigatorState>(find.byType(Navigator)).pop();
    await tester.pumpAndSettle();
    expect(find.text('Đã có phản hồi'), findsOneWidget);
    final calls = api.lists;
    await tester.pump(resultPollInterval * 3);
    await tester.pumpAndSettle();
    expect(api.lists, calls);
  });

  testWidgets('mixed prescriptions only add confirmed OTC items to the cart', (
    tester,
  ) async {
    cart.clear();
    addTearDown(cart.clear);
    await tester.pumpWidget(
      MaterialApp(home: PrescriptionRequestsPage(api: _PrescriptionApi())),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Đã có phản hồi'));
    await tester.pumpAndSettle();

    final add = find.text('Thêm vào giỏ');
    expect(add, findsOneWidget);
    expect(find.text('Chưa xác định được thuốc'), findsOneWidget);
    expect(find.text('Mua tại quầy. Mang theo toa thuốc.'), findsOneWidget);
    expect(find.text('Đơn vị: Hộp'), findsOneWidget);
    expect(find.textContaining('/hộp 10 viên'), findsOneWidget);
    expect(find.text('Địa chỉ mua tại quầy'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('prescription-counter-divider')),
      findsOneWidget,
    );
    expect(find.text('12 Nguyễn Trãi, TP.HCM'), findsOneWidget);
    expect(find.text('Tìm nhà thuốc'), findsNothing);

    await tester.ensureVisible(add);
    await tester.tap(add);
    await tester.pumpAndSettle();
    final line = cart.value.single;
    expect(line.prescriptionId, isNotNull);
    expect(line.prescriptionLine, 0);
    expect(line.unitPriceVnd, 25000);
    expect(line.quoteDeliveryFeeVnd, 12000);
    expect(line.packaging, 'Hộp 10 viên');
    expect(cart.acceptsSource(null), isFalse);
    expect(line.forMemberId, isNull);
  });
  testWidgets(
    'adding from the prescription tab keeps the cart button tappable',
    (tester) async {
      tester.view.physicalSize = const Size(320, 680);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      cart.clear();
      addTearDown(cart.clear);

      await tester.pumpWidget(
        MaterialApp(
          scaffoldMessengerKey: scaffoldMessengerKey,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: const TextScaler.linear(1.5)),
            child: child!,
          ),
          routes: {'s65': (_) => const Scaffold(body: Text('Giỏ thuốc đã mở'))},
          home: PrescriptionRequestsPage(
            api: _PrescriptionApi(sessionId: 'rx-session'),
            openChat: (context, id, {prescription}) =>
                Navigator.of(context).push<void>(
                  MaterialPageRoute(
                    builder: (_) => Scaffold(body: prescription),
                  ),
                ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Đã có phản hồi'));
      await tester.pumpAndSettle();
      final add = find.text('Thêm vào giỏ');
      await tester.ensureVisible(add);
      await tester.tap(add);
      await tester.pump();

      expect(find.text('Đã thêm 1 sản phẩm vào giỏ'), findsOneWidget);
      expect(find.byTooltip('Giỏ thuốc (1 đơn vị)'), findsOneWidget);
      await tester.ensureVisible(add);
      await tester.tap(add);
      await tester.pump();
      expect(find.byTooltip('Giỏ thuốc (2 đơn vị)'), findsOneWidget);
      expect(find.byType(SnackBar), findsNothing);
      final openCart = find.text('Mở giỏ thuốc');
      expect(openCart.hitTestable(), findsOneWidget);
      await tester.tap(openCart);
      await tester.pumpAndSettle();
      expect(find.text('Giỏ thuốc đã mở'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('patient opens the chat for an accepted prescription', (
    tester,
  ) async {
    final openedChats = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        home: PrescriptionRequestsPage(
          api: _PrescriptionApi(reviewed: false, sessionId: 'rx-chat1'),
          openChat: (_, sessionId, {prescription}) async {
            expect(prescription, isNotNull);
            openedChats.add(sessionId);
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Dược sĩ đang xem'));
    await tester.pumpAndSettle();
    expect(openedChats, ['rx-chat1']);
  });

  testWidgets(
    'change photo stays visible during OCR and ignores a superseded scan',
    (tester) async {
      final first = Completer<OcrResult>();
      var reads = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: PrescriptionComposePage(
            api: _PrescriptionApi(),
            pickImage: (_) async => _TestPhoto(),
            readPrescription: (_) => ++reads == 1
                ? first.future
                : Future.value(_scanResult('Thuốc từ ảnh mới')),
          ),
        ),
      );
      await tester.tap(find.text('Chọn từ thư viện'));
      await tester.pump();
      await tester.pump();
      expect(find.text('Đang đọc đơn thuốc'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('ocr-reading-progress')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('ocr-document-preview')),
        findsOneWidget,
      );
      final change = find.byKey(const ValueKey('rx-change-photo'));
      expect(change.hitTestable(), findsOneWidget);
      await tester.tap(change);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.text('Chọn ảnh có sẵn trong máy'));
      await tester.pumpAndSettle();
      first.complete(_scanResult('Thuốc từ ảnh cũ'));
      await tester.pumpAndSettle();
      expect(find.text('Thuốc từ ảnh mới'), findsOneWidget);
      expect(find.text('Thuốc từ ảnh cũ'), findsNothing);
    },
  );

  testWidgets(
    'changing photo after an unconfirmed submit checks whether the original was sent',
    (tester) async {
      final api = _UnconfirmedSubmitApi();
      var picks = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: PrescriptionComposePage(
            api: api,
            pickImage: (_) async {
              picks++;
              return _TestPhoto();
            },
            readPrescription: (_) async => _scanResult('Thuốc từ toa'),
          ),
        ),
      );
      await tester.tap(find.text('Chọn từ thư viện'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Gửi dược sĩ miễn phí'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Chưa xác nhận được toa đã gửi.'),
        findsOneWidget,
      );

      await tester.tap(find.byKey(const ValueKey('rx-change-photo')));
      await tester.pumpAndSettle();
      expect(picks, 1);
      expect(find.text('Lịch sử toa thuốc'), findsOneWidget);
    },
  );

  testWidgets(
    'readable OCR rows send the corrected name and return success to the shop',
    (tester) async {
      tester.view.physicalSize = const Size(320, 720);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      const name = 'Farzincol (Kẽm gluconat) 10mg tên thuốc dài';
      const replacement = 'Farzincol 10mg';
      final photo = _TestPhoto();
      final api = _PrescriptionApi();
      bool? sent;
      final compose = PrescriptionComposePage(
        api: api,
        returnOnSent: true,
        pickImage: (source) async {
          expect(source, ImageSource.gallery);
          return photo;
        },
        readPrescription: (_) async => OcrResult(
          drugs: [
            OcrDrug(
              name: name,
              dosage: '1 viên',
              instructions: 'Uống sáng',
              confidence: 1,
              isLowConfidence: false,
            ),
          ],
          sourceInfo: '',
          rawText: '',
        ),
      );

      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: const TextScaler.linear(1.5)),
            child: child!,
          ),
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () async {
                  sent = await Navigator.of(
                    context,
                  ).push<bool>(MaterialPageRoute(builder: (_) => compose));
                },
                child: const Text('Mua thuốc theo toa'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Mua thuốc theo toa'));
      await tester.pumpAndSettle();
      final gallery = find.text('Chọn từ thư viện');
      await tester.ensureVisible(gallery);
      await tester.tap(gallery);
      await tester.pumpAndSettle();

      final change = find.byKey(const ValueKey('rx-change-photo'));
      expect(change.hitTestable(), findsOneWidget);
      expect(find.text('Chụp lại'), findsNothing);
      await tester.tap(change);
      await tester.pumpAndSettle();
      expect(find.text('Chụp ảnh đơn thuốc'), findsOneWidget);
      await tester.tap(find.text('Chọn ảnh có sẵn trong máy'));
      await tester.pumpAndSettle();

      final title = find.text(name);
      expect(title, findsOneWidget);
      expect(find.byType(TextField), findsNothing);
      await tester.ensureVisible(title);
      await tester.tap(title);
      await tester.pumpAndSettle();
      final nameField = find.byKey(const ValueKey('rx-draft-name-0'));
      expect(nameField, findsOneWidget);
      // 184: liều máy đọc chỉ để xem; dược sĩ đối chiếu và xác nhận.
      expect(find.byKey(const ValueKey('rx-draft-0-dose')), findsNothing);
      expect(find.byKey(const ValueKey('rx-draft-facts-0')), findsOneWidget);
      expect(find.text('10mg'), findsWidgets);

      await tester.enterText(nameField, replacement);
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Gửi dược sĩ miễn phí'));
      await tester.pumpAndSettle();
      expect(api.submitted?.single.name, replacement);
      expect(api.submitted?.single.rx?.dose, 1);
      expect(api.submitted?.single.rx?.instructions, 'Uống sáng');
      expect(api.submitted?.single.details, contains('Liều mỗi lần: 1 viên'));
      expect(sent, isTrue);
      expect(find.text('Mua thuốc theo toa'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  test('DFOI-496/497: a line carries rx, the original and the change reason', () {
    final line = PrescriptionLine.fromJson({
      'name': 'Amoxicillin 500mg',
      'details': 'Liều mỗi lần: 1 viên',
      'rx': {'dose': 1, 'doseUnit': 'viên', 'days': 5},
      'rxOriginal': {'dose': 1, 'doseUnit': 'viên', 'days': 7},
      'rxChange': {'reason': 'Toa ghi 5 ngày', 'by': 'ph', 'at': '2026-12-04T03:00:00Z'},
    });
    expect(line.rx, const Rx(dose: 1, doseUnit: 'viên', days: 5));
    expect(line.rxOriginal, const Rx(dose: 1, doseUnit: 'viên', days: 7));
    expect(line.rxReason, 'Toa ghi 5 ngày');
    expect(line.transcription, {
      'name': 'Amoxicillin 500mg',
      'details': 'Liều mỗi lần: 1 viên',
      'rx': {'dose': 1, 'doseUnit': 'viên', 'days': 5},
    });
    expect(const PrescriptionLine(name: 'Cũ', details: 'Chỉ có chữ').transcription,
        {'name': 'Cũ', 'details': 'Chỉ có chữ'});
  });

  testWidgets('DFOI-496: an uncertain OCR line is flagged before expanding', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: PrescriptionComposePage(
        api: _PrescriptionApi(),
        pickImage: (_) async => _TestPhoto(),
        readPrescription: (_) async => OcrResult(
          drugs: [
            OcrDrug(name: 'Thuốc mờ', dosage: '', instructions: '', confidence: 0.4, isLowConfidence: true),
          ],
          sourceInfo: '',
          rawText: '',
        ),
      ),
    ));
    await tester.tap(find.text('Chọn từ thư viện'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('rx-draft-uncertain-0')), findsOneWidget);
  });

  testWidgets('184: compose shows the read dosage only; the pharmacist confirms it', (tester) async {
    final api = _PrescriptionApi();
    await tester.pumpWidget(MaterialApp(
      home: PrescriptionComposePage(
        api: api,
        pickImage: (_) async => _TestPhoto(),
        readPrescription: (_) async => OcrResult(
          drugs: [
            OcrDrug(name: 'Amoxicillin 500mg', dosage: '1 viên', instructions: 'Ngày 2 lần sau ăn',
                confidence: 0.95, isLowConfidence: false),
          ],
          sourceInfo: '',
          rawText: '',
        ),
      ),
    ));
    await tester.tap(find.text('Chọn từ thư viện'));
    await tester.pumpAndSettle();
    expect(find.text('Kiểm tra tên thuốc. Liều dùng do dược sĩ đối chiếu với ảnh toa và xác nhận.'), findsOneWidget);

    await tester.tap(find.text('Amoxicillin 500mg'));
    await tester.pumpAndSettle();
    expect(find.text('Liều máy đọc từ toa'), findsOneWidget);
    expect(find.text('Dược sĩ sẽ đối chiếu với ảnh toa và xác nhận liều. Bạn không cần sửa.'), findsOneWidget);
    expect(find.byKey(const ValueKey('rx-draft-0-dose')), findsNothing);
    await tester.tap(find.text('Gửi dược sĩ miễn phí'));
    await tester.pumpAndSettle();
    expect(api.submitted?.single.rx?.dose, 1);
  });

  testWidgets('DFOI-496/497: the result keeps the dosage and shows the change', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: PrescriptionRequestsPage(api: _PrescriptionApi()),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Đã có phản hồi'));
    await tester.pumpAndSettle();
    final change = find.text('Số ngày dùng: 7 ngày → 5 ngày');
    await tester.ensureVisible(change);
    expect(change, findsOneWidget);
    expect(find.text('Lý do: Toa ghi 5 ngày'), findsOneWidget);
    // Đã có kết quả: không còn cờ "máy đọc chưa chắc".
    expect(find.byKey(const ValueKey('rx-uncertain')), findsNothing);
  });
  test('187: a request carries the member it was bought for and its cancelled state', () {
    final r = PrescriptionRequest.fromJson({
      'id': 'r1',
      'createdAt': '2026-12-06T03:00:00Z',
      'status': 'CANCELLED',
      'forMemberId': 'm1',
      'forMemberName': 'Mẹ',
    });
    expect(r.forMemberId, 'm1');
    expect(r.forMemberName, 'Mẹ');
    expect(r.cancelled, isTrue);
    expect(r.settled, isTrue);
    expect(r.statusLabel, 'Đã huỷ');
    expect(PrescriptionRequest.fromJson({'id': 'r2', 'createdAt': '2026-12-06T03:00:00Z', 'status': 'WAITING'}).settled,
        isFalse);
  });

  test('187: cancelling a prescription that already has an order explains why', () {
    expect(prescriptionCancelError(PostgrestException(message: 'conflict: an order was placed from this prescription')),
        'Toa này đã có đơn đặt mua. Huỷ đơn ở "Đơn thuốc của tôi" trước.');
    expect(prescriptionCancelError(StateError('x')), 'Chưa huỷ được toa. Vui lòng thử lại.');
  });
  testWidgets('187: the host sends a prescription for a family member', (tester) async {
    final api = _PrescriptionApi(reviewed: false);
    await tester.pumpWidget(MaterialApp(
      home: PrescriptionComposePage(
        api: api,
        members: () async => [(id: 'm1', name: 'Mẹ')],
        pickImage: (_) async => _TestPhoto(),
        readPrescription: (_) async => _scanResult('Paracetamol 500mg'),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Toa của ai?'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('rx-for-m1')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Chọn từ thư viện'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Gửi dược sĩ miễn phí'));
    await tester.pumpAndSettle();
    expect(api.submitted, isNotNull);
    expect(api.submittedFor, 'm1');
  });

  testWidgets("187: no family to buy for, no picker; the request is the sender's own", (tester) async {
    final api = _PrescriptionApi(reviewed: false);
    await tester.pumpWidget(MaterialApp(
      home: PrescriptionComposePage(
        api: api,
        members: () async => [],
        pickImage: (_) async => _TestPhoto(),
        readPrescription: (_) async => _scanResult('Paracetamol 500mg'),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Toa của ai?'), findsNothing);
    await tester.tap(find.text('Chọn từ thư viện'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Gửi dược sĩ miễn phí'));
    await tester.pumpAndSettle();
    expect(api.submitted, isNotNull);
    expect(api.submittedFor, isNull);
  });
  testWidgets('187: the user cancels a prescription; it shows who it was for', (tester) async {
    final api = _CancelApi();
    await tester.pumpWidget(MaterialApp(
      scaffoldMessengerKey: scaffoldMessengerKey,
      home: PrescriptionRequestsPage(api: api),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Chờ dược sĩ'));
    await tester.pumpAndSettle();
    expect(find.text('Mua hộ: Mẹ'), findsOneWidget);

    final cancel = find.byKey(const ValueKey('rx-cancel'));
    await tester.ensureVisible(cancel);
    await tester.tap(cancel);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('rx-cancel-confirm')));
    await tester.pumpAndSettle();

    expect(api.cancelledId, 'prescription');
    expect(find.text('Đã huỷ'), findsOneWidget);
    expect(find.byKey(const ValueKey('rx-cancel')), findsNothing);
  });
}
