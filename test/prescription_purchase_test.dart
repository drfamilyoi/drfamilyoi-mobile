import 'dart:io';
import 'dart:typed_data';

import 'package:drfamilyoi_mobile_pharmacist/features/orders/cart.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/orders/prescription_purchase.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/rx/ocr_service.dart';
import 'package:drfamilyoi_mobile_pharmacist/screens/orders/prescription_purchase.dart';
import 'package:drfamilyoi_mobile_pharmacist/prototype/design.dart'
    show scaffoldMessengerKey;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:image_picker/image_picker.dart';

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

  @override
  Future<void> upload(String id, Uint8List bytes, String contentType) async {}

  @override
  Future<void> submit(String id, List<PrescriptionLine> lines) async {
    submitted = lines;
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
      lines: const [
        PrescriptionLine(
          name: 'Thuốc đọc từ toa',
          productName: 'Thuốc OTC đã xác nhận',
          classification: 'OTC',
          packaging: 'Hộp 10 viên',
          unitPriceVnd: 25000,
        ),
        PrescriptionLine(
          name: 'Thuốc ETC đã xác nhận',
          drugId: 'etc',
          classification: 'ETC',
        ),
        PrescriptionLine(name: 'Tên thuốc bị mờ'),
      ],
      reviewNote: 'Vui lòng gửi ảnh rõ hơn cho dòng cuối.',
    ),
  ];
}

void main() {
  GoogleFonts.config.allowRuntimeFetching = false;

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
    'readable OCR rows open editing inline and send the corrected name',
    (tester) async {
      tester.view.physicalSize = const Size(320, 720);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      const name = 'Farzincol (Kẽm gluconat) 10mg tên thuốc dài';
      const replacement = 'Farzincol 10mg';
      final photo = _TestPhoto();
      final api = _PrescriptionApi();

      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: const TextScaler.linear(1.5)),
            child: child!,
          ),
          home: PrescriptionComposePage(
            api: api,
            pickImage: (source) async {
              expect(source, ImageSource.gallery);
              return photo;
            },
            readPrescription: (File _) async => OcrResult(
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
          ),
        ),
      );
      final gallery = find.text('Chọn từ thư viện');
      await tester.ensureVisible(gallery);
      await tester.tap(gallery);
      await tester.pumpAndSettle();

      final title = find.text(name);
      expect(title, findsOneWidget);
      expect(find.byType(TextField), findsNothing);
      await tester.ensureVisible(title);
      await tester.tap(title);
      await tester.pumpAndSettle();
      final fields = find.byType(TextField);
      expect(fields, findsNWidgets(2));
      expect(
        tester.getRect(fields.last).top - tester.getRect(fields.first).bottom,
        greaterThanOrEqualTo(16),
      );

      await tester.enterText(fields.first, replacement);
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Gửi dược sĩ miễn phí'));
      await tester.pumpAndSettle();
      expect(api.submitted?.single.name, replacement);
      expect(find.text('Toa đã gửi'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
