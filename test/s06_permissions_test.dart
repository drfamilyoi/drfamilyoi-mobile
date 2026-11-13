import 'package:drfamilyoi_mobile_pharmacist/prototype/screens/screens_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Future<({List<String> calls})> pump(WidgetTester tester, {bool fail = false}) async {
    final calls = <String>[];
    await tester.pumpWidget(MaterialApp(
      home: S06(
        requestPermissions: () async {
          calls.add('request');
          if (fail) throw Exception('plugin');
        },
        onDone: (_) => calls.add('home'),
      ),
    ));
    return (calls: calls);
  }

  testWidgets('S06 chỉ liệt kê quyền app thật sự xin, không có "đồng bộ nền"', (tester) async {
    await pump(tester);
    expect(find.text('Thông báo & báo thức'), findsOneWidget);
    expect(find.text('Máy ảnh'), findsOneWidget);
    expect(find.textContaining('Đồng bộ'), findsNothing);
  });

  testWidgets('Cho phép thông báo xin quyền thật rồi mới vào app', (tester) async {
    final r = await pump(tester);
    await tester.tap(find.text('Cho phép thông báo'));
    await tester.pumpAndSettle();
    expect(r.calls, ['request', 'home']);
  });

  testWidgets('xin quyền lỗi vẫn vào app; Để sau không xin gì', (tester) async {
    final r = await pump(tester, fail: true);
    await tester.tap(find.text('Cho phép thông báo'));
    await tester.pumpAndSettle();
    expect(r.calls, ['request', 'home']);

    final later = await pump(tester);
    await tester.tap(find.text('Để sau'));
    await tester.pumpAndSettle();
    expect(later.calls, ['home']);
  });
}
