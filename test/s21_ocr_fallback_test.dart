// DFOI-313: S21 không đọc được toa thì hiện màn dự phòng, không bao giờ một lỗi thô hay S22 rỗng.
import 'dart:async';
import 'dart:io';

import 'package:drfamilyoi_mobile_pharmacist/features/rx/ocr_service.dart';
import 'package:drfamilyoi_mobile_pharmacist/prototype/screens/screens_rx.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:image_picker/image_picker.dart';

// PNG 1x1, để Image.file của S21 giải mã được.
const _png = [
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52, //
  0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01, 0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4,
  0x89, 0x00, 0x00, 0x00, 0x0D, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
  0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00, 0x00, 0x00, 0x00, 0x49, 0x45, 0x4E, 0x44, 0xAE,
  0x42, 0x60, 0x82,
];

void main() {
  testWidgets('đổi ảnh khi OCR đang chạy chỉ dùng kết quả của ảnh mới', (
    tester,
  ) async {
    GoogleFonts.config.allowRuntimeFetching = false;
    tester.view.physicalSize = const Size(390, 560);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final dir = Directory.systemTemp.createTempSync('s21-change');
    addTearDown(() => dir.deleteSync(recursive: true));
    final first = File('${dir.path}/first.png')..writeAsBytesSync(_png);
    final second = File('${dir.path}/second.png')..writeAsBytesSync(_png);
    final readFirst = Completer<OcrResult>();
    final readSecond = Completer<OcrResult>();
    final pickPhoto = Completer<File?>();
    final scanned = <String>[];
    final reviewed = <String>[];
    final navigator = GlobalKey<NavigatorState>();
    OcrResult result(String text) =>
        OcrResult(drugs: const [], sourceInfo: '', rawText: text);
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: navigator,
        home: const Scaffold(),
        onGenerateRoute: (settings) => MaterialPageRoute<void>(
          settings: settings,
          builder: (_) {
            if (settings.name == 's21') {
              return S21(
                pickPhoto: (source) {
                  expect(source, ImageSource.gallery);
                  return pickPhoto.future;
                },
                readPrescription: (photo) {
                  scanned.add(photo.path);
                  return photo.path == first.path
                      ? readFirst.future
                      : readSecond.future;
                },
              );
            }
            if (settings.name == 's22') {
              reviewed.add((settings.arguments! as RxScanResult).result.rawText);
            }
            return Scaffold(body: Text('route ${settings.name}'));
          },
        ),
      ),
    );
    navigator.currentState!.pushNamed('s21', arguments: first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    final change = find.byKey(const ValueKey('s21-change-photo'));
    expect(change.hitTestable(), findsOneWidget);
    expect(scanned, [first.path]);

    await tester.tap(change);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    await tester.tap(find.text('Chọn ảnh có sẵn trong máy'));
    await tester.pump();
    readFirst.complete(result('ảnh cũ'));
    await tester.pump(const Duration(milliseconds: 350));
    expect(reviewed, isEmpty);

    pickPhoto.complete(second);
    await tester.pump();
    expect(scanned, [first.path, second.path]);
    expect(first.existsSync(), isFalse);
    expect(find.text('Đang đọc đơn thuốc'), findsOneWidget);

    readSecond.complete(result('ảnh mới'));
    await tester.pumpAndSettle();
    expect(reviewed, ['ảnh mới']);
    expect(second.existsSync(), isFalse);
  });

  testWidgets('chưa đăng nhập và ML Kit lỗi: màn dự phòng OCR_003, ba lối đi tiếp, xoá ảnh khi rời',
      (tester) async {
    GoogleFonts.config.allowRuntimeFetching = false;
    // ML Kit trên máy test: kênh native lỗi ngay, như khi plugin hỏng.
    final recognition = Completer<dynamic>();
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('google_mlkit_text_recognizer'), (call) async {
      if (call.method == 'vision#startTextRecognizer') return recognition.future;
      return null;
    });
    tester.view.physicalSize = const Size(1080, 3200);
    addTearDown(tester.view.reset);
    final photo = File('${Directory.systemTemp.createTempSync('s21').path}/rx.png')..writeAsBytesSync(_png);
    final opened = <String?>[];

    await tester.pumpWidget(MaterialApp(
      onGenerateRoute: (settings) {
        opened.add(settings.name);
        if (settings.name == 's21') return MaterialPageRoute<void>(settings: settings, builder: (_) => const S21());
        return MaterialPageRoute<void>(settings: settings, builder: (_) => Scaffold(body: Text('route ${settings.name}')));
      },
      initialRoute: 's21',
    ));
    // initialRoute không mang arguments: đẩy S21 có ảnh lên trên.
    tester.state<NavigatorState>(find.byType(Navigator)).pushReplacementNamed('s21', arguments: photo);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    final progress = tester.widget<LinearProgressIndicator>(
      find.byKey(const ValueKey('ocr-reading-progress')),
    );
    expect(progress.value, isNull);
    expect(find.text('Đang đọc đơn thuốc'), findsOneWidget);
    expect(tester.widget<Image>(find.byType(Image).first).fit, BoxFit.contain);
    recognition.completeError(PlatformException(code: 'unavailable'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('ocr-reading-progress')), findsNothing);

    expect(find.text('Không nhận dạng được đơn thuốc. Vui lòng thử lại.'), findsOneWidget);
    expect(find.textContaining('(OCR_003)'), findsOneWidget);
    expect(find.text('Mẹo chụp ảnh'), findsOneWidget);
    expect(find.text('Chụp lại'), findsNothing);
    expect(find.text('Chọn ảnh khác'), findsNothing);
    final change = find.byKey(const ValueKey('s21-change-photo'));
    expect(change.hitTestable(), findsOneWidget);
    expect(find.textContaining('Bản sao ảnh trong app được xóa khi bạn rời màn quét.'), findsOneWidget);

    await tester.tap(change);
    await tester.pumpAndSettle();
    expect(find.text('Chụp ảnh đơn thuốc'), findsOneWidget);
    expect(find.text('Chọn ảnh có sẵn trong máy'), findsOneWidget);
    tester.state<NavigatorState>(find.byType(Navigator)).pop();
    await tester.pumpAndSettle();

    await tester.tap(find.text('Nhập tay'));
    await tester.pumpAndSettle();
    expect(find.text('route s19'), findsOneWidget);
    expect(photo.existsSync(), isFalse);
  });
}
