// The wizard's back arrow goes back to the screen underneath — it used to push a fresh copy of the
// previous step (S47 → new S46, S46 → new S45/S02), so the stack grew, S46 lost birthday + gender,
// and the system back gesture then walked through every duplicate.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/auth/auth_screens.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/auth/auth_service.dart';
import 'package:drfamilyoi_mobile_pharmacist/prototype/design.dart' show scaffoldMessengerKey;

final _nav = GlobalKey<NavigatorState>();

Future<void> _pumpWizard(WidgetTester tester, List<(String, String?)> stack) async {
  tester.view.physicalSize = const Size(1500, 2400); // Ahem: S03's resend label overflows 360 dp
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(
    navigatorKey: _nav,
    scaffoldMessengerKey: scaffoldMessengerKey,
    routes: {
      '/': (_) => const Scaffold(body: Text('below')),
      's02': (_) => const Scaffold(body: Text('s02 stub')),
      's05': (_) => const Scaffold(body: Text('s05 stub')),
      's03': (_) => const S03(),
      's04': (_) => const S04(),
      's45': (_) => const S45(),
      's46': (_) => const S46(),
      's47': (_) => const S47(),
    },
  ));
  for (final (r, args) in stack) {
    _nav.currentState!.pushNamed(r, arguments: args);
    await tester.pumpAndSettle();
  }
}

Future<void> _tapBack(WidgetTester tester) async {
  await tester.tap(find.byTooltip('Quay lại'));
  await tester.pumpAndSettle();
}

int _count(Type t) => find.byType(t, skipOffstage: false).evaluate().length;

void main() {
  tearDown(signUpDraft.clear);

  testWidgets('S47 back returns to the same S46, no new copy', (tester) async {
    signUpDraft.password = 'Secret123!';
    await _pumpWizard(tester, [('s45', null), ('s46', null), ('s47', null)]);
    await _tapBack(tester);
    expect(_count(S47), 0);
    expect(_count(S46), 1);
  });

  testWidgets('S46 back (email path) returns to S45 underneath', (tester) async {
    signUpDraft.password = 'Secret123!';
    await _pumpWizard(tester, [('s45', null), ('s46', null)]);
    await _tapBack(tester);
    expect(_count(S46), 0);
    expect(_count(S45), 1);
    expect(_nav.currentState!.canPop(), isTrue, reason: 'S45 is still above "/"');
  });

  testWidgets('S46 back (Google path, no password) returns to the screen that opened it', (tester) async {
    await _pumpWizard(tester, [('s46', null)]);
    await _tapBack(tester);
    expect(_count(S46), 0);
    expect(find.text('below'), findsOneWidget);
  });

  testWidgets('S04 back returns to the S02 that opened it', (tester) async {
    await _pumpWizard(tester, [('s02', null), ('s04', null)]);
    await _tapBack(tester);
    expect(_count(S04), 0);
    expect(find.text('s02 stub'), findsOneWidget);
    expect(_nav.currentState!.canPop(), isTrue, reason: 'no fresh S02 pushed');
    _nav.currentState!.pop();
    await tester.pumpAndSettle();
    expect(find.text('below'), findsOneWidget);
  });

  testWidgets('S45 reset back returns to S04 (S03 already replaced itself)', (tester) async {
    await _pumpWizard(tester, [('s02', null), ('s04', null), ('s45', 'reset')]);
    await _tapBack(tester);
    expect(_count(S45), 0);
    expect(_count(S04), 1);
  });

  testWidgets('S03 recovery: back and "Đổi email" both return to the same S04', (tester) async {
    await _pumpWizard(tester, [('s04', null), ('s03', 'recovery:a@b.vn')]);
    await _tapBack(tester);
    expect(_count(S03), 0);
    expect(_count(S04), 1);

    _nav.currentState!.pushNamed('s03', arguments: 'recovery:a@b.vn');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Đổi email'));
    await tester.pumpAndSettle();
    expect(_count(S03), 0);
    expect(_count(S04), 1);
  });

  testWidgets('S03 sign-up "Đổi email" returns to the same S05', (tester) async {
    await _pumpWizard(tester, [('s05', null), ('s03', 'signup:a@b.vn')]);
    await tester.tap(find.text('Đổi email'));
    await tester.pumpAndSettle();
    expect(_count(S03), 0);
    expect(find.text('s05 stub'), findsOneWidget);
    _nav.currentState!.pop();
    await tester.pumpAndSettle();
    expect(find.text('below'), findsOneWidget, reason: 'no second S05 underneath');
  });
}
