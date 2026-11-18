import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:drfamilyoi_mobile_pharmacist/prototype/screens/screens_profile.dart';

// C1.3: the camera reports the same QR again before the scanner route is gone.
// Navigator.pop always removes the top route, so a second pop used to close S99 too.
void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  testWidgets('repeated detections pop the scanner only, with the first code', (t) async {
    late void Function(String) onCode;
    String? result;
    await t.pumpWidget(MaterialApp(
      home: const Scaffold(body: Text('S11')),
      routes: {
        's99': (context) => Scaffold(
              body: Column(children: [
                const Text('S99'),
                Text('token: ${result ?? ''}'),
                TextButton(
                  onPressed: () async {
                    result = await Navigator.of(context).push<String>(MaterialPageRoute(
                      builder: (_) => QRScannerScreen(scannerForTest: (cb) {
                        onCode = cb;
                        return const SizedBox();
                      }),
                    ));
                  },
                  child: const Text('scan'),
                ),
              ]),
            ),
      },
    ));
    final nav = t.state<NavigatorState>(find.byType(Navigator));
    nav.pushNamed('s99');
    await t.pumpAndSettle();
    await t.tap(find.text('scan'));
    await t.pumpAndSettle();

    onCode('DFOI-ABCDEFGHIJ');
    await t.pump(const Duration(milliseconds: 100)); // exit transition still running
    onCode('DFOI-ABCDEFGHIJ');
    onCode('DFOI-ZZZZZZZZZZ');
    await t.pumpAndSettle();

    expect(find.text('S99'), findsOneWidget);
    expect(find.text('S11'), findsNothing);
    expect(result, 'DFOI-ABCDEFGHIJ');
  });

  // Fu 18/11: scanning the S12 QR inside the app put the whole Render link in the code field.
  testWidgets('the S12 link comes back as the bare code; a foreign QR keeps scanning', (t) async {
    late void Function(String) onCode;
    String? result;
    await t.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () async {
            result = await Navigator.of(context).push<String>(MaterialPageRoute(
              builder: (_) => QRScannerScreen(scannerForTest: (cb) {
                onCode = cb;
                return const SizedBox();
              }),
            ));
          },
          child: const Text('scan'),
        ),
      ),
    ));
    await t.tap(find.text('scan'));
    await t.pumpAndSettle();

    onCode('https://example.com/menu');
    await t.pump();
    expect(find.text('Mã QR này không phải lời mời vào nhóm DrFamilyOi.'), findsOneWidget);
    expect(find.byType(QRScannerScreen), findsOneWidget);

    onCode('https://drfamilyoi-frontend.onrender.com/invite/DFOI-ABCDE12345');
    await t.pumpAndSettle();
    expect(find.byType(QRScannerScreen), findsNothing);
    expect(result, 'DFOI-ABCDE12345');
  });
}
