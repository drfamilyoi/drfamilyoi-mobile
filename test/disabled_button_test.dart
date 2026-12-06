// Nút không có onTap phải trông và đọc là đã tắt (trước đây vẫn tô màu như nút bật).
import 'package:drfamilyoi_mobile_pharmacist/prototype/design.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Material _material(WidgetTester t, String label) =>
    t.widget<Material>(find.ancestor(of: find.text(label), matching: find.byType(Material)).first);
Color? _text(WidgetTester t, String label) => t.widget<Text>(find.text(label)).style?.color;

void main() {
  testWidgets('a button without onTap is greyed out and announced as disabled', (t) async {
    final handle = t.ensureSemantics();
    await t.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Column(children: [
          PrimaryButton('Bật', onTap: () {}),
          const PrimaryButton('Tắt'),
          const SecondaryButton('Phụ tắt'),
          const GhostButton('Ma tắt'),
        ]),
      ),
    ));
    expect(_material(t, 'Bật').color, isNot(T.n200));
    expect(_text(t, 'Bật'), T.shell);
    expect(_material(t, 'Tắt').color, T.n200);
    expect(_text(t, 'Tắt'), T.n500);
    expect(_text(t, 'Phụ tắt'), T.n500);
    expect(_text(t, 'Ma tắt'), T.n500);
    expect(t.getSemantics(find.text('Tắt')), matchesSemantics(isButton: true, hasEnabledState: true, label: 'Tắt'));
    expect(t.getSemantics(find.text('Bật')),
        matchesSemantics(isButton: true, hasEnabledState: true, isEnabled: true, hasTapAction: true, hasFocusAction: true, isFocusable: true, label: 'Bật'));
    handle.dispose();
  });
}
