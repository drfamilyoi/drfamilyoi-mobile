import 'dart:async';

import 'package:drfamilyoi_mobile_pharmacist/core/network/connection_banner.dart';
import 'package:drfamilyoi_mobile_pharmacist/core/network/page_connection.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/auth/session_guard.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:internet_connection_checker/internet_connection_checker.dart';

void main() {
  testWidgets(
    'a page that needs the server waits for retry and keeps the opened content on later disconnects',
    (tester) async {
      final changes = StreamController<InternetConnectionStatus>.broadcast();
      addTearDown(changes.close);
      var status = InternetConnectionStatus.disconnected;

      await tester.pumpWidget(
        MaterialApp(
          builder: (_, child) => ConnectionBanner(
            statusChanges: changes.stream,
            checkStatus: () async => status,
            serverFailures: const Stream.empty(),
            child: child!,
          ),
          home: const ConnectedPage(
            requiresConnection: true,
            title: 'Lịch hẹn',
            offlineMessage: 'Kết nối Internet để tải lịch hẹn.',
            child: Scaffold(body: TextField()),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Kết nối Internet để tải lịch hẹn.'), findsOneWidget);
      expect(find.byType(TextField), findsNothing);
      await tester.tap(find.text('Thử lại'));
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsNothing);

      status = InternetConnectionStatus.connected;
      await tester.tap(find.text('Thử lại'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Draft still here');

      changes.add(InternetConnectionStatus.disconnected);
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsNothing);
      expect(find.byType(ConnectionRetry), findsOneWidget);
      expect(find.text('Mất kết nối'), findsOneWidget);
      await tester.tap(find.text('Tiếp tục ngoại tuyến'));
      await tester.pumpAndSettle();
      expect(find.text('Draft still here'), findsOneWidget);
      expect(find.byType(ConnectionRetry), findsNothing);

      changes.add(InternetConnectionStatus.connected);
      await tester.pumpAndSettle();
      changes.add(InternetConnectionStatus.disconnected);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Thử lại'));
      await tester.pumpAndSettle();
      expect(find.text('Draft still here'), findsOneWidget);
      expect(find.byType(ConnectionRetry), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('offline startup and reconnect keep the nested route open', (
    tester,
  ) async {
    final changes = StreamController<InternetConnectionStatus>.broadcast();
    addTearDown(changes.close);

    await tester.pumpWidget(
      MaterialApp(
        builder: (_, child) => ConnectionBanner(
          statusChanges: changes.stream,
          checkStatus: () async => InternetConnectionStatus.disconnected,
          serverFailures: const Stream.empty(),
          child: child!,
        ),
        home: MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) =>
                        const Scaffold(body: Text('Đánh giá của tôi')),
                  ),
                ),
                child: const Text('Mở đánh giá'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.pump(ConnectionBanner.showLossAfter);
    expect(find.textContaining('Mất kết nối Internet'), findsOneWidget);
    await tester.tap(find.text('Mở đánh giá'));
    await tester.pumpAndSettle();
    expect(find.text('Đánh giá của tôi'), findsOneWidget);
    expect(find.textContaining('Mất kết nối Internet'), findsOneWidget);

    changes.add(InternetConnectionStatus.connected);
    await tester.pumpAndSettle();
    await tester.pump(ConnectionBanner.settleFor);
    expect(find.textContaining('Mất kết nối Internet'), findsNothing);
    expect(find.text('Đánh giá của tôi'), findsOneWidget);

    changes.add(InternetConnectionStatus.disconnected);
    await tester.pumpAndSettle();
    await tester.pump(ConnectionBanner.showLossAfter);
    expect(find.textContaining('Mất kết nối Internet'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'shared HTTP failures show a server warning and keep HTTP responses intact',
    (tester) async {
      final uri = Uri.parse('https://example.invalid');
      final client = SessionGuardClient(
        MockClient((request) async {
          if (request.url.path == '/unreachable') {
            throw http.ClientException('Network unavailable');
          }
          return http.Response('', request.url.path == '/gateway' ? 503 : 403);
        }),
      );
      addTearDown(client.close);
      await tester.pumpWidget(
        MaterialApp(
          builder: (_, child) => ConnectionBanner(
            statusChanges: const Stream.empty(),
            checkStatus: () async => InternetConnectionStatus.connected,
            serverFailures: SessionGuardClient.connectionFailures,
            child: child!,
          ),
          home: const Scaffold(body: Text('Trang thử nghiệm')),
        ),
      );
      await tester.pumpAndSettle();

      final warning = find.textContaining('Không thể kết nối đến máy chủ');
      expect((await client.get(uri.resolve('/denied'))).statusCode, 403);
      await tester.pump();
      expect(warning, findsNothing);

      expect((await client.get(uri.resolve('/gateway'))).statusCode, 503);
      await tester.pump();
      expect(warning, findsNothing);
      await tester.pump(ConnectionBanner.showLossAfter);
      expect(warning, findsOneWidget);
      await tester.pump(const Duration(seconds: 8));
      expect(warning, findsNothing);

      await expectLater(
        client.get(uri.resolve('/unreachable')),
        throwsA(isA<http.ClientException>()),
      );
      await tester.pumpAndSettle();
      await tester.pump(ConnectionBanner.showLossAfter);
      expect(warning, findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  group('green "connection restored" banner', () {
    Future<(StreamController<InternetConnectionStatus>, StreamController<Object?>, StreamController<Object?>)> open(
        WidgetTester tester, InternetConnectionStatus start) async {
      final changes = StreamController<InternetConnectionStatus>.broadcast();
      final failures = StreamController<Object?>.broadcast();
      final successes = StreamController<Object?>.broadcast();
      addTearDown(changes.close);
      addTearDown(failures.close);
      addTearDown(successes.close);
      await tester.pumpWidget(MaterialApp(
        builder: (_, child) => ConnectionBanner(
          statusChanges: changes.stream,
          checkStatus: () async => start,
          serverFailures: failures.stream,
          serverSuccesses: successes.stream,
          child: child!,
        ),
        home: const Scaffold(body: Text('page')),
      ));
      await tester.pumpAndSettle();
      return (changes, failures, successes);
    }

    testWidgets('no green banner at startup, even with server answers', (tester) async {
      final (_, _, successes) = await open(tester, InternetConnectionStatus.connected);
      successes.add(null);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('connection-restored')), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('brief internet and server interruptions do not show banners', (tester) async {
      final (changes, failures, successes) = await open(tester, InternetConnectionStatus.connected);
      final red = find.textContaining('Mất kết nối Internet');
      final serverRed = find.textContaining('Không thể kết nối đến máy chủ');
      final green = find.byKey(const ValueKey('connection-restored'));

      changes.add(InternetConnectionStatus.disconnected);
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(red, findsNothing);
      changes.add(InternetConnectionStatus.connected);
      await tester.pump();
      await tester.pump(ConnectionBanner.settleFor);
      expect(green, findsNothing);

      failures.add('be');
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(serverRed, findsNothing);
      successes.add('be');
      await tester.pump();
      await tester.pump(ConnectionBanner.settleFor);
      expect(serverRed, findsNothing);
      expect(green, findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('Internet back after offline: red, then green for 3 s, then nothing', (tester) async {
      final (changes, _, _) = await open(tester, InternetConnectionStatus.connected);
      changes.add(InternetConnectionStatus.disconnected);
      await tester.pumpAndSettle();
      await tester.pump(ConnectionBanner.showLossAfter);
      expect(find.textContaining('Mất kết nối Internet'), findsOneWidget);
      changes.add(InternetConnectionStatus.connected);
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 1));
      expect(find.textContaining('Mất kết nối Internet'), findsOneWidget);
      changes.add(InternetConnectionStatus.disconnected);
      await tester.pumpAndSettle();
      await tester.pump(ConnectionBanner.settleFor);
      expect(find.textContaining('Mất kết nối Internet'), findsOneWidget);
      expect(find.byKey(const ValueKey('connection-restored')), findsNothing);
      changes.add(InternetConnectionStatus.connected);
      await tester.pumpAndSettle();
      await tester.pump(ConnectionBanner.settleFor);
      expect(find.textContaining('Mất kết nối Internet'), findsNothing);
      expect(find.text('Đã kết nối lại Internet.'), findsOneWidget);
      await tester.pump(ConnectionBanner.restoredFor);
      expect(find.byKey(const ValueKey('connection-restored')), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('server answers again after a failure: green only after it stays up for settleFor', (tester) async {
      final (_, failures, successes) = await open(tester, InternetConnectionStatus.connected);
      failures.add('be');
      await tester.pumpAndSettle();
      await tester.pump(ConnectionBanner.showLossAfter);
      expect(find.text('Không thể kết nối đến máy chủ. Vui lòng thử lại.'), findsOneWidget);
      successes.add('be');
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('connection-restored')), findsNothing, reason: 'still settling');
      await tester.pump(ConnectionBanner.settleFor);
      expect(find.text('Không thể kết nối đến máy chủ. Vui lòng thử lại.'), findsNothing);
      expect(find.text('Đã kết nối lại máy chủ.'), findsOneWidget);
      await tester.pump(ConnectionBanner.restoredFor);
      expect(find.byKey(const ValueKey('connection-restored')), findsNothing);

      // Red banner already gone (8 s) when the server finally answers: still say it is back.
      failures.add('be');
      await tester.pump();
      await tester.pump(ConnectionBanner.showLossAfter);
      await tester.pump(const Duration(seconds: 8));
      expect(find.text('Không thể kết nối đến máy chủ. Vui lòng thử lại.'), findsNothing);
      successes.add('be');
      await tester.pump(ConnectionBanner.settleFor);
      expect(find.text('Đã kết nối lại máy chủ.'), findsOneWidget);
      await tester.pump(ConnectionBanner.restoredFor);
      successes.add('be');
      await tester.pump(ConnectionBanner.settleFor);
      expect(find.byKey(const ValueKey('connection-restored')), findsNothing, reason: 'no repeat once healthy');
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('server starting up (answers and failures mixed) never flips to green', (tester) async {
      final (_, failures, successes) = await open(tester, InternetConnectionStatus.connected);
      failures.add('be');
      await tester.pump();
      await tester.pump(ConnectionBanner.showLossAfter);
      for (var i = 0; i < 6; i++) {
        failures.add('be');
        await tester.pump(const Duration(milliseconds: 600));
        successes.add('be');
        await tester.pump(const Duration(milliseconds: 600));
        expect(find.byKey(const ValueKey('connection-restored')), findsNothing, reason: 'round $i');
        expect(find.text('Không thể kết nối đến máy chủ. Vui lòng thử lại.'), findsOneWidget);
      }
      await tester.pump(ConnectionBanner.settleFor);
      expect(find.text('Đã kết nối lại máy chủ.'), findsOneWidget, reason: 'once it stays up');
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('another server answering does not count as the failed one coming back', (tester) async {
      final (_, failures, successes) = await open(tester, InternetConnectionStatus.connected);
      failures.add('be');
      await tester.pumpAndSettle();
      await tester.pump(ConnectionBanner.showLossAfter);
      successes.add('supabase');
      await tester.pump(ConnectionBanner.settleFor);
      expect(find.byKey(const ValueKey('connection-restored')), findsNothing);
      expect(find.text('Không thể kết nối đến máy chủ. Vui lòng thử lại.'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    test('SessionGuardClient reports a server answer as a success, 503 as a failure', () async {
      var ok = 0, bad = 0;
      final a = SessionGuardClient.connectionSuccesses.listen((_) => ok++);
      final b = SessionGuardClient.connectionFailures.listen((_) => bad++);
      final client = SessionGuardClient(MockClient((r) async => http.Response('', r.url.path == '/down' ? 503 : 404)));
      await client.get(Uri.parse('https://be.test/x'));
      await client.get(Uri.parse('https://be.test/down'));
      await Future<void>.delayed(Duration.zero);
      expect([ok, bad], [1, 1]);
      await a.cancel();
      await b.cancel();
    });
  });

  group('Fu 18/11: phone locked / app in background', () {
    final red = find.textContaining('Mất kết nối Internet');
    final green = find.byKey(const ValueKey('connection-restored'));

    Future<StreamController<InternetConnectionStatus>> open(
        WidgetTester tester, InternetConnectionStatus Function() check) async {
      final changes = StreamController<InternetConnectionStatus>.broadcast();
      addTearDown(changes.close);
      await tester.pumpWidget(MaterialApp(
        builder: (_, child) => ConnectionBanner(
          statusChanges: changes.stream,
          checkStatus: () async => check(),
          serverFailures: const Stream.empty(),
          child: child!,
        ),
        home: const Scaffold(body: Text('page')),
      ));
      await tester.pumpAndSettle();
      return changes;
    }

    void lifecycle(WidgetTester tester, AppLifecycleState state) =>
        tester.binding.handleAppLifecycleStateChanged(state);

    testWidgets('a probe that fails while locked does not show the red strip after unlock', (tester) async {
      var status = InternetConnectionStatus.connected;
      final changes = await open(tester, () => status);
      lifecycle(tester, AppLifecycleState.paused);
      changes.add(InternetConnectionStatus.disconnected); // Doze: the 10 s probe fails
      await tester.pump(const Duration(minutes: 5));
      lifecycle(tester, AppLifecycleState.resumed);
      await tester.pump();
      await tester.pump(ConnectionBanner.showLossAfter + ConnectionBanner.resumeGrace);
      expect(red, findsNothing);
      expect(green, findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('red strip from before the lock clears at once on unlock, without the green strip', (tester) async {
      var status = InternetConnectionStatus.connected;
      final changes = await open(tester, () => status);
      changes.add(InternetConnectionStatus.disconnected);
      await tester.pump();
      await tester.pump(ConnectionBanner.showLossAfter);
      expect(red, findsOneWidget);
      lifecycle(tester, AppLifecycleState.paused);
      await tester.pump(const Duration(minutes: 1));
      lifecycle(tester, AppLifecycleState.resumed);
      await tester.pump();
      await tester.pump();
      expect(red, findsNothing);
      expect(green, findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('network still waking up on unlock: no red during the grace window, rechecked after it', (tester) async {
      var status = InternetConnectionStatus.connected;
      final changes = await open(tester, () => status);
      lifecycle(tester, AppLifecycleState.paused);
      status = InternetConnectionStatus.disconnected;
      lifecycle(tester, AppLifecycleState.resumed);
      await tester.pump();
      changes.add(InternetConnectionStatus.disconnected);
      await tester.pump(ConnectionBanner.resumeGrace - const Duration(milliseconds: 100));
      expect(red, findsNothing);
      status = InternetConnectionStatus.connected; // Wi-Fi is back before the grace ends
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(ConnectionBanner.showLossAfter);
      expect(red, findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('really offline after unlock: red once the grace window has passed', (tester) async {
      var status = InternetConnectionStatus.connected;
      await open(tester, () => status);
      lifecycle(tester, AppLifecycleState.paused);
      status = InternetConnectionStatus.disconnected;
      lifecycle(tester, AppLifecycleState.resumed);
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(red, findsNothing);
      await tester.pump(ConnectionBanner.resumeGrace);
      await tester.pump(ConnectionBanner.showLossAfter);
      expect(red, findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  });
}
