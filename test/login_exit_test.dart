import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/auth/auth_screens.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  GoogleFonts.config.allowRuntimeFetching = false;
  final exits = <MethodCall>[];
  setUp(() {
    exits.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
          if (call.method == 'SystemNavigator.pop') exits.add(call);
          return null;
        });
  });
  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null);
  });
  Future<GlobalKey<NavigatorState>> start(WidgetTester t) async {
    final navigator = GlobalKey<NavigatorState>();
    await t.pumpWidget(
      MaterialApp(
        navigatorKey: navigator,
        theme: ThemeData(platform: TargetPlatform.android),
        home: const S02(),
        routes: {'other': (_) => const Scaffold(body: Text('Other screen'))},
      ),
    );
    await t.pumpAndSettle();
    return navigator;
  }

  testWidgets(
    'login first Back prompts; second Back exits without popping login',
    (t) async {
      final navigator = await start(t);
      await t.binding.handlePopRoute();
      await t.pump();
      expect(
        find.text('Nhấn quay lại lần nữa để thoát ứng dụng.'),
        findsOneWidget,
      );
      expect(exits, isEmpty);
      expect(find.byType(S02), findsOneWidget);
      expect(navigator.currentState!.canPop(), isFalse);
      await t.binding.handlePopRoute();
      await t.pump();
      expect(exits, hasLength(1));
      expect(find.byType(S02), findsOneWidget);
      await t.pumpWidget(const SizedBox());
    },
  );

  testWidgets('Back after the two-second window prompts again', (t) async {
    await start(t);
    await t.binding.handlePopRoute();
    await t.pump(const Duration(seconds: 3));
    await t.binding.handlePopRoute();
    await t.pump();
    expect(exits, isEmpty);
    await t.binding.handlePopRoute();
    await t.pump();
    expect(exits, hasLength(1));
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('visiting another route resets the exit window', (t) async {
    final navigator = await start(t);
    await t.binding.handlePopRoute();
    await t.pump();
    navigator.currentState!.pushNamed('other');
    await t.pump(const Duration(milliseconds: 350));
    await t.binding.handlePopRoute();
    await t.pump(const Duration(milliseconds: 350));
    expect(find.byType(S02), findsOneWidget);
    await t.binding.handlePopRoute();
    await t.pump();
    expect(exits, isEmpty);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('background and resume resets the exit window', (t) async {
    await start(t);
    await t.binding.handlePopRoute();
    await t.pump();
    for (final state in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      t.binding.handleAppLifecycleStateChanged(state);
    }
    await t.binding.handlePopRoute();
    await t.pump();
    expect(exits, isEmpty);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets(
    'Back with the keyboard visible dismisses input without arming exit',
    (t) async {
      await start(t);
      await t.tap(find.byType(TextField).first);
      t.view.viewInsets = const FakeViewPadding(bottom: 250);
      await t.pump();
      await t.binding.handlePopRoute();
      await t.pump();
      expect(exits, isEmpty);
      expect(
        find.text('Nhấn quay lại lần nữa để thoát ứng dụng.'),
        findsNothing,
      );
      t.view.resetViewInsets();
      await t.pump();
      await t.binding.handlePopRoute();
      await t.pump();
      expect(exits, isEmpty);
      expect(
        find.text('Nhấn quay lại lần nữa để thoát ứng dụng.'),
        findsOneWidget,
      );
      await t.pumpWidget(const SizedBox());
    },
  );
}
