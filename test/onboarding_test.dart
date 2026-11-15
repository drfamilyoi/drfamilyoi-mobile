import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:internet_connection_checker/internet_connection_checker.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:drfamilyoi_mobile_pharmacist/core/network/page_connection.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/auth/auth_screens.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/auth/onboarding_preferences.dart';
import 'package:drfamilyoi_mobile_pharmacist/prototype/screens/screens_auth.dart';
import 'package:drfamilyoi_mobile_pharmacist/prototype/app.dart';
import 'package:drfamilyoi_mobile_pharmacist/prototype/design.dart' show PrimaryButton, SecondaryButton;

class _LoginConnectionChecker extends Fake implements InternetConnectionChecker {
  final changes = StreamController<InternetConnectionStatus>.broadcast();
  var status = InternetConnectionStatus.disconnected;

  @override
  Stream<InternetConnectionStatus> get onStatusChange => changes.stream;

  @override
  Future<InternetConnectionStatus> get connectionStatus async => status;
}

Widget app(GlobalKey<NavigatorState> navigator) => MaterialApp(
  navigatorKey: navigator,
  initialRoute: 's01',
  routes: {
    's01': (_) => const S01(),
    's48': (_) => const S48(),
    's02': (_) => const Scaffold(body: Text('Login screen')),
  },
);

Future<void> start(WidgetTester t, GlobalKey<NavigatorState> navigator) async {
  await t.pumpWidget(app(navigator));
  await t.pump(const Duration(milliseconds: 901));
  await t.pumpAndSettle();
}

void main() {
  GoogleFonts.config.allowRuntimeFetching = false;
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('production login shows offline retry and preserves input on reconnect', (tester) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final checker = _LoginConnectionChecker();
    addTearDown(checker.changes.close);
    await tester.pumpWidget(DrFamilyOiApp(
      introductionCompleted: true,
      connectionChecker: checker,
    ));
    await tester.pumpAndSettle();

    final form = find.byType(S02);
    final warning = find.descendant(of: form, matching: find.textContaining('Kết nối Internet để đăng nhập'));
    final submit = find.descendant(of: form, matching: find.byType(PrimaryButton));
    // v2: Google is the "Đăng nhập nhanh" card (an InkWell), not a SecondaryButton.
    final google = find.ancestor(
        of: find.descendant(of: form, matching: find.text('Tiếp tục với Google')), matching: find.byType(InkWell));
    expect(find.byType(ConnectionRetry), findsOneWidget);
    expect(warning, findsOneWidget);
    expect(submit, findsNothing);
    expect(google, findsNothing);

    checker.status = InternetConnectionStatus.connected;
    await tester.tap(find.text('Thử lại'));
    await tester.pumpAndSettle();
    expect(warning, findsNothing);
    expect(tester.widget<PrimaryButton>(submit).onTap, isNotNull);
    expect(tester.widget<InkWell>(google.first).onTap, isNotNull);
    await tester.enterText(find.byType(TextField).first, 'qa@example.com');

    checker.changes.add(InternetConnectionStatus.disconnected);
    await tester.pumpAndSettle();
    expect(warning, findsOneWidget);
    expect(find.byType(TextField), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('Thử lại'));
    await tester.pumpAndSettle();
    expect(find.text('qa@example.com'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('returning signed-out startup paints login on its first frame', (
    t,
  ) async {
    SharedPreferences.setMockInitialValues({
      OnboardingPreferences.completedKey: true,
    });
    final completed = await OnboardingPreferences.completed();
    await t.pumpWidget(DrFamilyOiApp(introductionCompleted: completed));
    for (final delay in [
      Duration.zero,
      const Duration(milliseconds: 16),
      const Duration(milliseconds: 950),
    ]) {
      await t.pump(delay);
      expect(find.byType(S02), findsOneWidget);
      expect(find.byType(S01), findsNothing);
      expect(find.byType(S48), findsNothing);
      expect(find.text('Không bao giờ quên một liều'), findsNothing);
    }
    await t.pumpWidget(const SizedBox());
  });

  testWidgets(
    'stale introduction route never paints slides for a returning device',
    (t) async {
      SharedPreferences.setMockInitialValues({
        OnboardingPreferences.completedKey: true,
      });
      final navigator = GlobalKey<NavigatorState>();
      await t.pumpWidget(
        MaterialApp(
          navigatorKey: navigator,
          home: const S48(),
          routes: {'s02': (_) => const Scaffold(body: Text('Login screen'))},
        ),
      );
      for (var frame = 0; frame < 25; frame++) {
        expect(find.text('Không bao giờ quên một liều'), findsNothing);
        expect(find.text('Bỏ qua'), findsNothing);
        await t.pump(const Duration(milliseconds: 16));
      }
      expect(find.text('Login screen'), findsOneWidget);
      expect(navigator.currentState!.canPop(), isFalse);
      await t.pumpWidget(const SizedBox());
    },
  );

  for (final exit in ['Bỏ qua', 'Bắt đầu', 'Đã có tài khoản? Đăng nhập ngay']) {
    testWidgets(
      '$exit persists completion and removes slides from Back history',
      (t) async {
        final navigator = GlobalKey<NavigatorState>();
        await start(t, navigator);
        expect(find.byType(S48), findsOneWidget);
        if (exit == 'Bắt đầu') {
          for (var i = 0; i < 2; i++) {
            await t.tap(find.text('Tiếp tục'));
            await t.pumpAndSettle();
          }
        }
        await t.tap(find.text(exit));
        await t.pumpAndSettle();
        expect(find.text('Login screen'), findsOneWidget);
        expect(await OnboardingPreferences.completed(), isTrue);
        expect(navigator.currentState!.canPop(), isFalse);
        await t.binding.handlePopRoute();
        await t.pumpAndSettle();
        expect(find.byType(S48), findsNothing);
        expect(find.text('Login screen'), findsOneWidget);

        // Recreate the widget tree and navigator while retaining device storage.
        await t.pumpWidget(const SizedBox());
        final restarted = GlobalKey<NavigatorState>();
        await start(t, restarted);
        expect(find.text('Login screen'), findsOneWidget);
        expect(find.byType(S48), findsNothing);
        expect(restarted.currentState!.canPop(), isFalse);
        await t.pumpWidget(const SizedBox());
      },
    );
  }

  testWidgets(
    'early splash tap and timer cannot stack or restore introduction',
    (t) async {
      SharedPreferences.setMockInitialValues({
        OnboardingPreferences.completedKey: true,
      });
      final navigator = GlobalKey<NavigatorState>();
      await t.pumpWidget(app(navigator));
      await t.tap(find.text('DrFamilyOi'));
      await t.pumpAndSettle();
      expect(find.text('Login screen'), findsOneWidget);
      await t.pump(const Duration(seconds: 2));
      await t.pumpAndSettle();
      expect(find.byType(S48), findsNothing);
      expect(navigator.currentState!.canPop(), isFalse);
      await t.pumpWidget(const SizedBox());
    },
  );
}
