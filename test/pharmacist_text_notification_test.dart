import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/auth/push_notification_service.dart';
import 'package:drfamilyoi_mobile_pharmacist/pharmacist/tab_shell.dart';
import 'package:drfamilyoi_mobile_pharmacist/pharmacist/screens/records_settings.dart';

Map<String, dynamic> push({
  String type = 'CONSULTATION_MESSAGE',
  String role = 'PHARMACIST',
}) => {
  'type': type,
  'recipient_role': role,
  'session_id': '11111111-1111-4111-8111-111111111111',
  'event_id': '22222222-2222-4222-8222-222222222222',
};
Future<void> showShell(
  WidgetTester t,
  GlobalKey<NavigatorState> nav, {
  String initial = 'p11',
}) async {
  t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  final observer = RouteObserver<ModalRoute<dynamic>>();
  await t.pumpWidget(
    MaterialApp(
      navigatorKey: nav,
      navigatorObservers: [observer],
      home: Scaffold(
        body: PharmacistTabShell(
          initialRoute: initial,
          observer: observer,
          builderFor: (route) =>
              (_) => (Center(child: Text(route))),
        ),
      ),
    ),
  );
  await t.pumpAndSettle();
}

void main() {
  testWidgets('pharmacist settings groups required notices behind a disclosure', (t) async {
    t.view.physicalSize = const Size(360, 740);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(1.6)),
        child: child!,
      ),
      routes: {'p55': (_) => const Scaffold(body: Text('Hộp thư mở'))},
      home: const P36Settings(),
    ));
    await t.pumpAndSettle();
    expect(find.byType(SwitchListTile), findsOneWidget);
    expect(find.text('Bảo mật tài khoản'), findsNothing);
    final requiredNotices = find.text('Thông báo luôn bật');
    await t.ensureVisible(requiredNotices);
    await t.pumpAndSettle();
    await t.tap(requiredNotices);
    await t.pumpAndSettle();
    expect(find.text('Bảo mật tài khoản'), findsOneWidget);
    expect(find.byType(SwitchListTile), findsOneWidget);
    expect(t.takeException(), isNull);
    final inbox = find.text('Hộp thư thông báo');
    await t.ensureVisible(inbox);
    await t.pumpAndSettle();
    await t.tap(inbox);
    await t.pumpAndSettle();
    expect(find.text('Hộp thư mở'), findsOneWidget);
  });

  testWidgets(
    'only visible duty/queue silence pharmacist texts, never other push types or patients',
    (t) async {
      final nav = GlobalKey<NavigatorState>();
      await showShell(t, nav);
      for (final route in pharmacistTabRoutes) {
        t
            .widget<PageView>(find.byType(PageView))
            .controller!
            .jumpToPage(pharmacistTabRoutes.toList().indexOf(route));
        await t.pumpAndSettle();
        expect(
          pharmacistTextOnList(push()),
          route == 'p11' || route == 'p17',
          reason: route,
        );
        expect(pharmacistTextOnList(push(role: 'PATIENT')), false);
        for (final type in [
          'CONSULTATION_PENDING',
          'CONSULTATION_STATE',
          'BOOKING_DUE',
          'INCOMING_CALL',
          'CONSULT_ENDED',
        ]) {
          expect(pharmacistTextOnList(push(type: type)), false, reason: type);
        }
        expect(pharmacistTextOnList({'type': 'CONSULTATION_MESSAGE'}), false);
      }
      await t.pumpWidget(const SizedBox());
      expect(pharmacistMessageListVisible, false);
    },
  );
  testWidgets(
    'covered route and background stop silencing; return and resume restore it',
    (t) async {
      final nav = GlobalKey<NavigatorState>();
      await showShell(t, nav, initial: 'p17');
      expect(pharmacistTextOnList(push()), true);
      nav.currentState!.push(
        MaterialPageRoute<void>(
          builder: (_) => const Scaffold(body: Text('Detail')),
        ),
      );
      await t.pumpAndSettle();
      expect(pharmacistTextOnList(push()), false);
      nav.currentState!.pop();
      await t.pumpAndSettle();
      expect(pharmacistTextOnList(push()), true);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await t.pump();
      expect(pharmacistTextOnList(push()), false);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await t.pump();
      expect(pharmacistTextOnList(push()), true);
      await t.pumpWidget(const SizedBox());
      expect(pharmacistTextOnList(push()), false);
    },
  );
  test(
    'unsuppressed foreground local notifications preserve Android channel and explicitly present on iOS',
    () {
      const android = AndroidNotificationDetails(
        'consultation_messages',
        'Messages',
      );
      final details = foregroundNotificationDetails(
        const NotificationDetails(android: android),
      );
      expect(details.android, same(android));
      expect(details.iOS!.presentAlert, true);
      expect(details.iOS!.presentSound, true);
      expect(details.iOS!.presentBadge, true);
    },
  );
}
