import 'package:drfamilyoi_mobile_pharmacist/features/settings/text_size.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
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
}
