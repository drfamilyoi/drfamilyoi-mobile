import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:drfamilyoi_mobile_pharmacist/mode_switch.dart';
import 'package:drfamilyoi_mobile_pharmacist/pharmacist/data/backend.dart' show PharmError;
import 'package:drfamilyoi_mobile_pharmacist/pharmacist/data/pharmacist_repo.dart' show PharmacistDutyState;

/// App gốc thu nhỏ: cùng [rootNavigatorKey] và [rootRouteObserver] như
/// `DrFamilyOiApp`, nhưng route chỉ là một dòng chữ.
Widget _app({String initial = 's14'}) => MaterialApp(
  navigatorKey: rootNavigatorKey,
  navigatorObservers: [rootRouteObserver],
  initialRoute: initial,
  onGenerateRoute: (s) => MaterialPageRoute(
    settings: s,
    builder: (_) => Scaffold(body: Text('route ${s.name}')),
  ),
);

String? _top() => rootRouteObserver.top?.settings.name;

void main() {
  for (final pharmacist in [false, true]) {
    final role = pharmacist ? 'pharmacist' : 'customer';
    for (final action in ['cancel', 'back', 'outside', 'confirm']) {
      testWidgets('$role logout requires explicit confirmation: $action', (
        tester,
      ) async {
        Widget logoutPage() => Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => confirmSignOutEverywhere(context),
              child: Text('Logout $role'),
            ),
          ),
        );
        await tester.pumpWidget(
          MaterialApp(
            navigatorKey: rootNavigatorKey,
            navigatorObservers: [rootRouteObserver],
            home: pharmacist
                ? Navigator(
                    onGenerateRoute: (_) =>
                        MaterialPageRoute(builder: (_) => logoutPage()),
                  )
                : logoutPage(),
            routes: {'s02': (_) => const Scaffold(body: Text('signed out'))},
          ),
        );
        await tester.tap(find.text('Logout $role'));
        await tester.pumpAndSettle();
        expect(find.byType(AlertDialog), findsOneWidget);
        expect(find.text('signed out'), findsNothing);
        switch (action) {
          case 'cancel':
            await tester.tap(find.text('Hủy'));
          case 'back':
            await tester.binding.handlePopRoute();
          case 'outside':
            await tester.tapAt(const Offset(5, 5));
          case 'confirm':
            await tester.tap(find.text('Đăng xuất'));
        }
        await tester.pumpAndSettle();
        expect(find.byType(AlertDialog), findsNothing);
        expect(
          find.text('signed out'),
          action == 'confirm' ? findsOneWidget : findsNothing,
        );
        if (action == 'confirm') {
          expect(rootNavigatorKey.currentState!.canPop(), isFalse);
        } else {
          expect(find.text('Logout $role'), findsOneWidget);
          // A cancelled dialog must allow another logout attempt.
          await tester.tap(find.text('Logout $role'));
          await tester.pumpAndSettle();
          expect(find.byType(AlertDialog), findsOneWidget);
          await tester.tap(find.text('Hủy'));
          await tester.pumpAndSettle();
        }
        await tester.pumpWidget(const SizedBox());
      });
    }
  }

  testWidgets('mất phiên trong chế độ dược sĩ thì cả app về s02', (
    tester,
  ) async {
    await tester.pumpWidget(_app());
    // Chế độ dược sĩ là một route không tên đè lên app người dùng.
    rootNavigatorKey.currentState!.push(
      MaterialPageRoute(builder: (_) => const Scaffold(body: Text('p07'))),
    );
    await tester.pumpAndSettle();
    expect(_top(), isNull);

    onSignedOut();
    await tester.pumpAndSettle();

    expect(find.text('route s02'), findsOneWidget);
    expect(find.text('p07'), findsNothing);
    expect(
      rootNavigatorKey.currentState!.canPop(),
      isFalse,
      reason: 'không còn S14 nào nằm dưới để quay lại như đang đăng nhập',
    );
  });

  testWidgets('mất phiên ở màn cần đăng nhập của app người dùng cũng về s02', (
    tester,
  ) async {
    await tester.pumpWidget(_app());
    rootNavigatorKey.currentState!.pushNamed('s44');
    await tester.pumpAndSettle();

    onSignedOut();
    await tester.pumpAndSettle();

    expect(_top(), 's02');
    expect(rootNavigatorKey.currentState!.canPop(), isFalse);
  });

  // s45 không arg là bước 3/5 của wizard đăng ký, thuộc cửa đăng nhập như s46.
  for (final route in ['s01', 's45', 's46']) {
    testWidgets('$route thuộc cửa đăng nhập, không bị chen vào', (
      tester,
    ) async {
      await tester.pumpWidget(_app(initial: route));
      await tester.pumpAndSettle();

      onSignedOut();
      await tester.pumpAndSettle();

      expect(_top(), route);
      expect(find.text('route $route'), findsOneWidget);
    });
  }

  // Ba chế độ còn lại của S45 đều đang đăng nhập thật, và S45 không còn tự
  // đăng xuất ở chế độ nào — mất phiên ở đó phải về s02 như mọi màn khác.
  for (final mode in ['reset', 'change', 'change-otp']) {
    testWidgets('mất phiên ở s45 "$mode" thì về s02', (tester) async {
      await tester.pumpWidget(_app());
      rootNavigatorKey.currentState!.pushNamed('s45', arguments: mode);
      await tester.pumpAndSettle();
      expect(_top(), 's45');

      onSignedOut();
      await tester.pumpAndSettle();

      expect(_top(), 's02');
      expect(rootNavigatorKey.currentState!.canPop(), isFalse);
    });
  }

  // S03 'change:' mở từ S45 'change' lúc đang đăng nhập — không phải cửa
  // đăng nhập. 'signup:'/'recovery:' thì vẫn là.
  testWidgets('mất phiên ở s03 "change:" thì về s02', (tester) async {
    await tester.pumpWidget(_app());
    rootNavigatorKey.currentState!.pushNamed(
      's03',
      arguments: 'change:lan@drfamilyoi.com',
    );
    await tester.pumpAndSettle();

    onSignedOut();
    await tester.pumpAndSettle();

    expect(_top(), 's02');
    expect(rootNavigatorKey.currentState!.canPop(), isFalse);
  });

  for (final arg in [
    'signup:lan@drfamilyoi.com',
    'recovery:lan@drfamilyoi.com',
  ]) {
    testWidgets('s03 "$arg" vẫn thuộc cửa đăng nhập', (tester) async {
      await tester.pumpWidget(_app(initial: 's02'));
      rootNavigatorKey.currentState!.pushNamed('s03', arguments: arg);
      await tester.pumpAndSettle();

      onSignedOut();
      await tester.pumpAndSettle();

      expect(_top(), 's03');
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

  // Dược sĩ đang trong ca bấm Đăng xuất: hỏi trước, đồng ý thì ra ca rồi mới đăng xuất.
  group('pharmacist on shift', () {
    Future<List<String>> run(
      WidgetTester tester, {
      required PharmacistDutyState duty,
      required String tap,
      Object? stopError,
    }) async {
      final calls = <String>[];
      await tester.pumpWidget(MaterialApp(
        navigatorKey: rootNavigatorKey,
        navigatorObservers: [rootRouteObserver],
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => confirmSignOutEverywhere(
                context,
                pharmacist: true,
                readDuty: () async => duty,
                stopDuty: () async {
                  calls.add('stop');
                  if (stopError != null) throw stopError;
                },
              ),
              child: const Text('Logout'),
            ),
          ),
        ),
        routes: {'s02': (_) => const Scaffold(body: Text('signed out'))},
      ));
      await tester.tap(find.text('Logout'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(tap));
      await tester.pumpAndSettle();
      if (find.text('signed out').evaluate().isNotEmpty) calls.add('signed out');
      return calls;
    }

    for (final duty in [PharmacistDutyState.on, PharmacistDutyState.confirm]) {
      testWidgets('$duty: warns, ends the shift, then signs out', (tester) async {
        await tester.pumpWidget(const SizedBox());
        final calls = <String>[];
        final pending = run(tester, duty: duty, tap: 'Ra ca và đăng xuất');
        calls.addAll(await pending);
        expect(calls, ['stop', 'signed out']);
      });
    }

    testWidgets('dialog text says logging out ends the shift', (tester) async {
      await tester.pumpWidget(MaterialApp(
        navigatorKey: rootNavigatorKey,
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => confirmSignOutEverywhere(context,
                  pharmacist: true, readDuty: () async => PharmacistDutyState.on, stopDuty: () async {}),
              child: const Text('Logout'),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('Logout'));
      await tester.pumpAndSettle();
      expect(find.text('Bạn đang trong ca trực'), findsOneWidget);
      expect(find.text('Đăng xuất sẽ kết thúc ca trực của bạn. Bạn có muốn tiếp tục?'), findsOneWidget);
      await tester.tap(find.text('Hủy'));
      await tester.pumpAndSettle();
    });

    testWidgets('cancel keeps the shift and the session', (tester) async {
      expect(await run(tester, duty: PharmacistDutyState.on, tap: 'Hủy'), isEmpty);
      expect(find.text('Logout'), findsOneWidget);
    });

    testWidgets('ending the shift fails: stays signed in', (tester) async {
      final calls = await run(tester,
          duty: PharmacistDutyState.on,
          tap: 'Ra ca và đăng xuất',
          stopError: const PharmError('Hãy ra ca trên thiết bị đang giữ ca.'));
      expect(calls, ['stop']);
      expect(find.text('Logout'), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
    });

    for (final duty in [PharmacistDutyState.off, PharmacistDutyState.otherDevice]) {
      testWidgets('$duty: plain logout, no shift change', (tester) async {
        final calls = await run(tester, duty: duty, tap: 'Đăng xuất');
        expect(calls, ['signed out']);
        expect(find.text('Bạn đang trong ca trực'), findsNothing);
      });
    }
  });
}
