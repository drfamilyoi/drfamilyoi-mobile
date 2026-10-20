import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
// ignore: implementation_imports
import 'package:google_fonts/src/google_fonts_base.dart' as font_test;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/consultation_attention.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/auth/push_notification_service.dart';
import 'package:drfamilyoi_mobile_pharmacist/prototype/design.dart' as customer;
import 'package:drfamilyoi_mobile_pharmacist/pharmacist/design.dart'
    as pharmacist;

class _TestFontManifest implements AssetManifest {
  @override
  List<String> listAssets() => ['assets/SourceSerif4-SemiBold.ttf'];
  @override
  List<AssetMetadata>? getAssetVariants(String key) => null;
}

void main() {
  testWidgets(
    'attention polling pauses in background and refreshes on resume',
    (tester) async {
      final events = StreamController<void>.broadcast();
      var reads = 0;
      final controller = ConsultationAttentionController(
        accountId: () => 'account',
        read: () async {
          reads++;
          return ConsultationAttentionSnapshot(
            appointmentDue: false,
            pharmacistMessage: false,
            serverNow: DateTime.utc(2026),
          );
        },
      );
      controller.start(events.stream);
      await tester.pump();
      expect(reads, 1);
      controller.didChangeAppLifecycleState(AppLifecycleState.paused);
      await tester.pump(const Duration(seconds: 15));
      expect(reads, 1);
      controller.didChangeAppLifecycleState(AppLifecycleState.resumed);
      await tester.pump();
      expect(reads, 2);
      controller.dispose();
      await events.close();
    },
  );
  testWidgets('red tab badges fit narrow screens at enlarged text scale', (
    tester,
  ) async {
    GoogleFonts.config.allowRuntimeFetching = false;
    // Local stand-in font for layout QA; production typography is unchanged.
    final oldManifest = font_test.assetManifest;
    font_test.assetManifest = _TestFontManifest();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMessageHandler(
          'flutter/assets',
          (_) async => ByteData.sublistView(
            File('assets/fonts/Roboto-Bold.ttf').readAsBytesSync(),
          ),
        );
    addTearDown(() {
      font_test.assetManifest = oldManifest;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMessageHandler('flutter/assets', null);
    });
    final controller = ConsultationAttentionController(
      accountId: () => 'test',
      read: () async => ConsultationAttentionSnapshot(
        appointmentDue: true,
        pharmacistMessage: true,
        serverNow: DateTime.utc(2026),
      ),
    );
    await controller.refresh();
    await tester.runAsync(() async {
      final data = ByteData.sublistView(
        File('assets/fonts/Roboto-Bold.ttf').readAsBytesSync(),
      );
      await (FontLoader('Roboto')..addFont(Future.value(data))).load();
      final config = File('.dart_tool/package_config.json').absolute;
      final packages =
          jsonDecode(config.readAsStringSync())['packages'] as List;
      final package = packages.firstWhere(
        (dynamic p) => p['name'] == 'phosphoricons_flutter',
      );
      final root = config.uri.resolve('${package['rootUri']}/');
      for (final (family, file) in [
        ('PhosphorDuotone', 'Phosphor-Duotone.ttf'),
        ('PhosphorRegular', 'Phosphor.ttf'),
      ]) {
        final bytes = File.fromUri(
          root.resolve('lib/fonts/$file'),
        ).readAsBytesSync();
        await (FontLoader(
          'packages/phosphoricons_flutter/$family',
        )..addFont(Future.value(ByteData.sublistView(bytes)))).load();
      }
    });
    final key = GlobalKey();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: RepaintBoundary(
              key: key,
              child: SizedBox(
                width: 360,
                child: MediaQuery(
                  data: const MediaQueryData(
                    textScaler: TextScaler.linear(1.3),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      customer.BottomTabBar(
                        active: 2,
                        onTap: (_) {},
                        attention: controller,
                      ),
                      pharmacist.PharmTabBar(
                        active: 'p17',
                        attention: controller,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.runAsync(() => GoogleFonts.pendingFonts());
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    final boundary =
        key.currentContext!.findRenderObject() as RenderRepaintBoundary;
    await tester.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: 2);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      await File(
        'build/consultation-attention-tabs.png',
      ).writeAsBytes(bytes!.buffer.asUint8List());
      image.dispose();
    });
    await tester.pumpWidget(const SizedBox());
    controller.dispose();
  });
  final now = DateTime.utc(2026, 10, 20, 2, 22);
  ConsultationAttentionSnapshot snapshot({
    bool due = false,
    bool message = false,
    DateTime? next,
  }) => ConsultationAttentionSnapshot(
    appointmentDue: due,
    pharmacistMessage: message,
    serverNow: now,
    nextAppointmentAt: next,
  );
  testWidgets(
    'appointment badge appears at server-relative due time and tab taps never clear it',
    (tester) async {
      GoogleFonts.config.allowRuntimeFetching = false;
      var reads = 0, tabs = 0;
      var value = snapshot(next: now.add(const Duration(seconds: 1)));
      final controller = ConsultationAttentionController(
        accountId: () => 'patient',
        read: () async {
          reads++;
          return value;
        },
      );
      await controller.refresh();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Column(
              children: [
                customer.BottomTabBar(
                  active: 0,
                  onTap: (_) => tabs++,
                  attention: controller,
                ),
                pharmacist.PharmTabBar(active: 'p11', attention: controller),
              ],
            ),
          ),
        ),
      );
      expect(find.text('!'), findsNothing);
      // Delay the server refresh after the scheduled moment; local due indication is immediate.
      value = snapshot(due: true);
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();
      expect(find.text('!'), findsNWidgets(3));
      await tester.tap(find.text('DƯỢC SĨ'));
      await tester.pump();
      expect(tabs, 1);
      expect(find.text('!'), findsNWidgets(3));
      expect(reads, 2);
      value = snapshot();
      await controller.refresh();
      await tester.pump();
      expect(find.text('!'), findsNothing);
      await tester.pumpWidget(const SizedBox());
      controller.dispose();
    },
  );
  testWidgets(
    'message alert marks only pharmacist tabs and an outage preserves it',
    (tester) async {
      var fail = false;
      final controller = ConsultationAttentionController(
        accountId: () => 'pharmacist',
        read: () async {
          if (fail) throw Exception('offline');
          return snapshot(message: true);
        },
      );
      await controller.refresh();
      await tester.pumpWidget(
        MaterialApp(
          home: Column(
            children: [
              customer.BottomTabBar(
                active: 2,
                onTap: (_) {},
                attention: controller,
              ),
              pharmacist.PharmTabBar(active: 'p11', attention: controller),
            ],
          ),
        ),
      );
      expect(find.text('!'), findsNWidgets(2));
      fail = true;
      await controller.refresh();
      await tester.pump();
      expect(find.text('!'), findsNWidgets(2));
      await tester.pumpWidget(const SizedBox());
      controller.dispose();
    },
  );
  test(
    'account switch fences old responses; logout immediately clears all badges',
    () async {
      String? actor = 'first';
      final old = Completer<ConsultationAttentionSnapshot>();
      final controller = ConsultationAttentionController(
        accountId: () => actor,
        read: () => actor == 'first' ? old.future : Future.value(snapshot()),
      );
      final first = controller.refresh();
      actor = 'second';
      await controller.refresh();
      old.complete(snapshot(due: true, message: true));
      await first;
      expect(controller.appointmentDue, false);
      expect(controller.pharmacistAlert, false);
      actor = null;
      await controller.refresh();
      expect(controller.appointmentDue, false);
      controller.dispose();
    },
  );
  test(
    'due notification payload preserves role for foreground and cold tap routing',
    () {
      for (final role in ['PATIENT', 'PHARMACIST']) {
        final payload = serverPushPayload({
          'type': 'BOOKING_DUE',
          'bookingId': 'booking',
          'role': role,
        });
        expect(isServerPushPayload(payload), true);
        final route = bookingPushDestination(payload)!;
        expect(route.pharmacist, role == 'PHARMACIST');
        expect(route.route, role == 'PHARMACIST' ? 'p47' : 's51');
      }
    },
  );
}
