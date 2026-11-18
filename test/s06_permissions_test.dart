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
        onLater: (_) => calls.add('settings'),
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

  testWidgets('xin quyền lỗi vẫn vào app; Để sau không xin gì, mở Cài đặt', (tester) async {
    final r = await pump(tester, fail: true);
    await tester.tap(find.text('Cho phép thông báo'));
    await tester.pumpAndSettle();
    expect(r.calls, ['request', 'home']);

    final later = await pump(tester);
    await tester.tap(find.text('Để sau'));
    await tester.pumpAndSettle();
    expect(later.calls, ['settings']);
  });

  testWidgets('mở từ Cài đặt: Để sau quay lại Cài đặt, không về trang chủ (Fu 18/11)', (tester) async {
    final calls = <String>[];
    await tester.pumpWidget(MaterialApp(
      routes: {
        '/': (c) => Scaffold(body: TextButton(onPressed: () => Navigator.pushNamed(c, 's06'), child: const Text('S44'))),
        's06': (_) => S06(onDone: (_) => calls.add('home'), onLater: (_) => calls.add('settings')),
      },
    ));
    await tester.tap(find.text('S44'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Để sau'));
    await tester.pumpAndSettle();
    expect(find.text('S44'), findsOneWidget);
    expect(calls, isEmpty);
  });
}
