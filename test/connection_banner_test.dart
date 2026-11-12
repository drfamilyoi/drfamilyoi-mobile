import 'dart:async';

import 'package:drfamilyoi_mobile_pharmacist/core/network/connection_banner.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/auth/session_guard.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:internet_connection_checker/internet_connection_checker.dart';

void main() {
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
    expect(find.textContaining('Mất kết nối Internet'), findsOneWidget);
    await tester.tap(find.text('Mở đánh giá'));
    await tester.pumpAndSettle();
    expect(find.text('Đánh giá của tôi'), findsOneWidget);
    expect(find.textContaining('Mất kết nối Internet'), findsOneWidget);

    changes.add(InternetConnectionStatus.connected);
    await tester.pumpAndSettle();
    expect(find.textContaining('Mất kết nối Internet'), findsNothing);
    expect(find.text('Đánh giá của tôi'), findsOneWidget);

    changes.add(InternetConnectionStatus.disconnected);
    await tester.pumpAndSettle();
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
      expect(warning, findsOneWidget);
      await tester.pump(const Duration(seconds: 8));
      expect(warning, findsNothing);

      await expectLater(
        client.get(uri.resolve('/unreachable')),
        throwsA(isA<http.ClientException>()),
      );
      await tester.pumpAndSettle();
      expect(warning, findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
