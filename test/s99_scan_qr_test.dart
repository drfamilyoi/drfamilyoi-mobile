import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:drfamilyoi_mobile_pharmacist/prototype/screens/screens_profile.dart';

// S99 "Nhập mã mời": nút "Quét mã QR" mở camera trong app và điền mã đã quét.
void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  Future<void> open(WidgetTester t, Future<String?> Function(BuildContext) scan) async {
    await t.binding.setSurfaceSize(const Size(430, 1400));
    addTearDown(() => t.binding.setSurfaceSize(null));
    await t.pumpWidget(MaterialApp(home: S99(scanForTest: scan)));
    await t.pumpAndSettle();
  }

  String field(WidgetTester t) => t.widget<TextField>(find.byType(TextField)).controller!.text;

  testWidgets('scanning fills the invite code', (t) async {
    var scans = 0;
    await open(t, (_) async {
      scans++;
      return 'DFOI-ABCDE12345';
    });
    expect(find.byKey(const Key('s99-scan-qr')), findsOneWidget);
    expect(find.text('Quét mã QR'), findsOneWidget);
    await t.tap(find.byKey(const Key('s99-scan-qr')));
    await t.pumpAndSettle();
    expect(scans, 1);
    expect(field(t), 'DFOI-ABCDE12345');
    expect(find.text('Mã mời không hợp lệ.'), findsNothing);
  });

  testWidgets('closing the scanner keeps what was typed', (t) async {
    await open(t, (_) async => null);
    await t.enterText(find.byType(TextField), 'DFOI-');
    await t.tap(find.byKey(const Key('s99-scan-qr')));
    await t.pumpAndSettle();
    expect(field(t), 'DFOI-');
  });
}
