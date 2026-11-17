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

  final signInLink = find.textContaining('Đã có tài khoản?', findRichText: true);

  testWidgets('S02 chuyển tài khoản → S05 → "Đăng nhập" → S02 → back về màn dưới', (tester) async {
    await open(tester, 'switch');
    final nav = tester.state<NavigatorState>(find.byType(Navigator));
    nav.pushNamed('s05', arguments: s05FromLogin);
    await tester.pumpAndSettle();
    expect(find.byType(S05), findsOneWidget);
    // Fu 17/11: S05 has no back arrow; the sign-in link is the way back.
    expect(backArrow, findsNothing);
    await tester.ensureVisible(signInLink);
    await tester.tap(signInLink);
    await tester.pumpAndSettle();
    expect(find.byType(S05), findsNothing);
    expect(find.byType(S02), findsOneWidget);
    await tester.tap(backArrow);
    await tester.pumpAndSettle();
    expect(find.text('pharmacist'), findsOneWidget);
  });

  testWidgets('S05 không có nút back', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: S05()));
    expect(backArrow, findsNothing);
  });

  testWidgets('S05 mở thẳng (không từ S02): "Đăng nhập" thay S05 bằng S02', (tester) async {
    await open(tester, null);
    final nav = tester.state<NavigatorState>(find.byType(Navigator));
    nav.pushNamed('s05');
    await tester.pumpAndSettle();
    await tester.ensureVisible(signInLink);
    await tester.tap(signInLink);
    await tester.pumpAndSettle();
    expect(find.byType(S05), findsNothing);
    expect(find.byType(S02), findsOneWidget, reason: 'replaced, not stacked on the S02 below');
  });

  testWidgets('P07 → S05 (switch) → "Đăng nhập" → S02 switch → back về P07', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: const Text('pharmacist'),
      onGenerateRoute: (s) => MaterialPageRoute(
          settings: s, builder: (_) => s.name == 's05' ? const S05() : const S02()),
    ));
    tester.state<NavigatorState>(find.byType(Navigator)).pushNamed('s05', arguments: 'switch');
    await tester.pumpAndSettle();
    await tester.ensureVisible(signInLink);
    await tester.tap(signInLink);
    await tester.pumpAndSettle();
    expect(find.byType(S02), findsOneWidget);
    expect(find.byType(DoubleBackToExit), findsNothing);
    await tester.tap(backArrow);
    await tester.pumpAndSettle();
    expect(find.text('pharmacist'), findsOneWidget);
  });
}
