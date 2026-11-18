import 'package:drfamilyoi_mobile_pharmacist/features/settings/text_size.dart';
import 'package:drfamilyoi_mobile_pharmacist/prototype/screens/screens_misc.dart' show S44;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<double> scaleOf(WidgetTester tester) async {
    late double scaled;
    await tester.pumpWidget(MaterialApp(
      builder: (context, child) => TextSizeLayer(child: child!),
      home: Builder(builder: (context) {
        scaled = MediaQuery.textScalerOf(context).scale(10);
        return const SizedBox();
      }),
    ));
    await tester.pumpAndSettle();
    return scaled;
  }

  testWidgets('Cỡ chữ nhân thêm vào cỡ chữ của máy và được lưu lại', (tester) async {
    expect(await scaleOf(tester), 10);

    await setTextSize(TextSize.large);
    await tester.pump();
    expect(await scaleOf(tester), closeTo(11.5, 1e-9));
    expect((await SharedPreferences.getInstance()).getString('text_size_v1'), 'large');

    textSize.value = TextSize.normal;
    await loadTextSize();
    expect(textSize.value, TextSize.large, reason: 'mở lại app đọc lựa chọn đã lưu');

    await setTextSize(TextSize.small);
    await tester.pump();
    expect(await scaleOf(tester), closeTo(9, 1e-9));
    await setTextSize(TextSize.normal);
  });

  testWidgets('Cài đặt mở bộ chọn cỡ chữ và quay lại đúng trang đã mở', (tester) async {
    GoogleFonts.config.allowRuntimeFetching = false;
    addTearDown(() => setTextSize(TextSize.normal));
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: Builder(
        builder: (context) => TextButton(
          onPressed: () => Navigator.of(context).pushNamed('s44'),
          child: const Text('Mở cài đặt'),
        ),
      )),
      routes: {'s44': (_) => const S44()},
    ));
    await tester.tap(find.text('Mở cài đặt'));
    await tester.pumpAndSettle();
    expect(find.text('Cài đặt'), findsOneWidget);
    final textSizeRow = find.byKey(const ValueKey('s44-text-size'));
    await tester.ensureVisible(textSizeRow);
    await tester.tap(find.text('Cỡ chữ'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('text-size-large')));
    await tester.pumpAndSettle();
    expect(textSize.value, TextSize.large);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.descendant(of: textSizeRow, matching: find.text(TextSize.large.label)), findsOneWidget);
    await tester.tap(find.byTooltip('Quay lại'));
    await tester.pumpAndSettle();
    expect(find.text('Mở cài đặt'), findsOneWidget);
  });

}
