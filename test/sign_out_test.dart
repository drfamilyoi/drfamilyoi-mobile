import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:drfamilyoi_mobile_pharmacist/mode_switch.dart';

/// App gốc thu nhỏ: cùng [rootNavigatorKey] và [rootRouteObserver] như
/// `DrFamilyOiApp`, nhưng route chỉ là một dòng chữ.
Widget _app({String initial = 's14'}) => MaterialApp(
      navigatorKey: rootNavigatorKey,
      navigatorObservers: [rootRouteObserver],
      initialRoute: initial,
      onGenerateRoute: (s) => MaterialPageRoute(
          settings: s, builder: (_) => Scaffold(body: Text('route ${s.name}'))),
    );

String? _top() => rootRouteObserver.top?.settings.name;

void main() {
  testWidgets('mất phiên trong chế độ dược sĩ thì cả app về s02', (tester) async {
    await tester.pumpWidget(_app());
    // Chế độ dược sĩ là một route không tên đè lên app người dùng.
    rootNavigatorKey.currentState!.push(MaterialPageRoute(
        builder: (_) => const Scaffold(body: Text('p07'))));
    await tester.pumpAndSettle();
    expect(_top(), isNull);

    onSignedOut();
    await tester.pumpAndSettle();

    expect(find.text('route s02'), findsOneWidget);
    expect(find.text('p07'), findsNothing);
    expect(rootNavigatorKey.currentState!.canPop(), isFalse,
        reason: 'không còn S14 nào nằm dưới để quay lại như đang đăng nhập');
  });

  testWidgets('mất phiên ở màn cần đăng nhập của app người dùng cũng về s02',
      (tester) async {
    await tester.pumpWidget(_app());
    rootNavigatorKey.currentState!.pushNamed('s44');
    await tester.pumpAndSettle();

    onSignedOut();
    await tester.pumpAndSettle();

    expect(_top(), 's02');
    expect(rootNavigatorKey.currentState!.canPop(), isFalse);
  });

  for (final route in ['s01', 's45']) {
    testWidgets('$route tự đăng xuất rồi tự điều hướng, không bị chen vào',
        (tester) async {
      await tester.pumpWidget(_app(initial: route));
      await tester.pumpAndSettle();

      onSignedOut();
      await tester.pumpAndSettle();

      expect(_top(), route);
      expect(find.text('route $route'), findsOneWidget);
    });
  }

  testWidgets('pop trả route trên cùng về route bên dưới', (tester) async {
    await tester.pumpWidget(_app(initial: 's02'));
    rootNavigatorKey.currentState!.pushNamed('s05');
    await tester.pumpAndSettle();
    expect(_top(), 's05');

    rootNavigatorKey.currentState!.pop();
    await tester.pumpAndSettle();
    expect(_top(), 's02');
  });
}
