import 'package:drfamilyoi_mobile_pharmacist/features/auth/auth_screens.dart';
import 'package:drfamilyoi_mobile_pharmacist/prototype/design.dart' show RoundIconButton;
import 'package:drfamilyoi_mobile_pharmacist/widgets/double_back_to_exit.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';

// DFOI-324: S02 mở đè lên chế độ dược sĩ ('switch') phải lùi về được, không "bấm lần nữa để thoát".
void main() {
  Future<void> open(WidgetTester tester, Object? arg) async {
    await tester.pumpWidget(MaterialApp(
      home: const Text('pharmacist'),
      onGenerateRoute: (s) => MaterialPageRoute(
          settings: s, builder: (_) => s.name == 's05' ? const S05() : const S02()),
    ));
    tester.state<NavigatorState>(find.byType(Navigator)).pushNamed('s02', arguments: arg);
    await tester.pumpAndSettle();
  }

  final backArrow = find.byWidgetPredicate(
      (w) => w is RoundIconButton && w.icon == PhosphorIconsRegular.arrowLeft);

  testWidgets('S02 mở để chuyển tài khoản: có nút back, back về màn dưới', (tester) async {
    await open(tester, 'switch');
    expect(find.byType(DoubleBackToExit), findsNothing);
    await tester.tap(backArrow);
    await tester.pumpAndSettle();
    expect(find.text('pharmacist'), findsOneWidget);
  });

  testWidgets('S02 thường vẫn chặn back bằng DoubleBackToExit, không có nút back', (tester) async {
    await open(tester, null);
    expect(find.byType(DoubleBackToExit), findsOneWidget);
    expect(backArrow, findsNothing);
  });

  testWidgets('S02 chuyển tài khoản → S05 → back → S02 → back về màn dưới', (tester) async {
    await open(tester, 'switch');
    final nav = tester.state<NavigatorState>(find.byType(Navigator));
    nav.pushNamed('s05');
    await tester.pumpAndSettle();
    expect(find.byType(S05), findsOneWidget);
    await tester.tap(backArrow.last);
    await tester.pumpAndSettle();
    expect(find.byType(S05), findsNothing);
    expect(find.byType(S02), findsOneWidget);
    await tester.tap(backArrow);
    await tester.pumpAndSettle();
    expect(find.text('pharmacist'), findsOneWidget);
  });
}
