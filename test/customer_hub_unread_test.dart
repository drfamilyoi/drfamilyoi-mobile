// ignore: implementation_imports
import 'package:google_fonts/src/google_fonts_base.dart' as font_test;
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/auth/push_notification_service.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/consultation_attention.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/consultation_models.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/consultation_runtime.dart';
import 'package:drfamilyoi_mobile_pharmacist/prototype/customer_tab_activity.dart';
import 'package:drfamilyoi_mobile_pharmacist/screens/consultation/consultation_hub.dart';
import 'consultation_test.dart' as f;
import 'dfoi_297_test.dart' as hub;
import 'hub_fakes.dart';

class _FontManifest implements AssetManifest {
  @override
  List<String> listAssets() => [
    'assets/SourceSerif4-Regular.ttf',
    'assets/SourceSerif4-Medium.ttf',
    'assets/SourceSerif4-SemiBold.ttf',
    'assets/SourceSerif4-Bold.ttf',
  ];
  @override
  List<AssetMetadata>? getAssetVariants(String key) => null;
}

Map<String, dynamic> push({
  String role = 'PATIENT',
  String type = 'CONSULTATION_MESSAGE',
}) => {
  'type': type,
  'recipient_role': role,
  'session_id': f.session,
  'event_id': f.event,
};
void main() {
  GoogleFonts.config.allowRuntimeFetching = false;
  testWidgets(
    'open chat bubble tracks incoming count, hides zero and caps99+ without changing button size',
    (t) async {
      await t.runAsync(() async {
        for (final variant in ['regular', '500', '600', '700']) {
          final loader = FontLoader('SourceSerif4_$variant');
          loader.addFont(
            File(
              'build/SourceSerif4-$variant.ttf',
            ).readAsBytes().then((b) => ByteData.sublistView(b)),
          );
          await loader.load();
        }
        final icons = FontLoader(
          'packages/phosphoricons_flutter/PhosphorDuotone',
        );
        icons.addFont(
          rootBundle.load(
            'packages/phosphoricons_flutter/lib/fonts/Phosphor-Duotone.ttf',
          ),
        );
        await icons.load();
      });
      final oldManifest = font_test.assetManifest;
      font_test.assetManifest = _FontManifest();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMessageHandler('flutter/assets', (message) async {
            final name = const StringCodec().decodeMessage(message) ?? '';
            final variant = name.contains('SemiBold')
                ? '600'
                : name.contains('Medium')
                ? '500'
                : name.contains('Bold')
                ? '700'
                : 'regular';
            return ByteData.sublistView(
              File('build/SourceSerif4-$variant.ttf').readAsBytesSync(),
            );
          });
      addTearDown(() {
        font_test.assetManifest = oldManifest;
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMessageHandler('flutter/assets', null);
      });
      t.view.physicalSize = const Size(360, 800);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      final capture = GlobalKey();
      var counts = <String, int>{f.session: 3};
      final attention = ConsultationAttentionController(
        accountId: () => f.patient,
        read: () async => ConsultationAttentionSnapshot(
          appointmentDue: false,
          pharmacistMessage: false,
          patientMessage: counts.isNotEmpty,
          unreadBySession: counts,
          serverNow: f.now,
        ),
      );
      await attention.refresh();
      final repo = hub.HubRepository()
        ..own = [hub.session(f.session, ConsultationStatus.active)];
      await t.pumpWidget(
        MaterialApp(
          theme: ThemeData(fontFamily: 'SourceSerif4_regular'),
          navigatorObservers: [consultationRouteObserver],
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: const TextScaler.linear(1.3)),
            child: RepaintBoundary(key: capture, child: child!),
          ),
          home: S31ConsultationDirectory(
            repository: repo,
            bookings: HubBookings(),
            eligibility: HubEligibility(),
            attention: attention,
          ),
        ),
      );
      await t.pumpAndSettle();
      final badge = find.byKey(
        const ValueKey('consultation-unread-${f.session}'),
      );
      final button = find.byKey(const ValueKey('hub-chat-action-${f.session}'));
      expect(badge, findsOneWidget);
      expect(
        find.descendant(of: badge, matching: find.text('3')),
        findsOneWidget,
      );
      final width = t.getSize(button).width;
      counts = {};
      await attention.refresh();
      await t.pump();
      expect(badge, findsNothing);
      counts = {f.session: 120};
      await attention.refresh();
      await t.pump();
      expect(
        find.descendant(of: badge, matching: find.text('99+')),
        findsOneWidget,
      );
      expect(t.getSize(button).width, width);
      final layoutError = t.takeException();
      final boundary =
          capture.currentContext!.findRenderObject() as RenderRepaintBoundary;
      await t.runAsync(() async {
        final image = await boundary.toImage(pixelRatio: 2);
        final data = await image.toByteData(format: ui.ImageByteFormat.png);
        await File(
          'build/customer-open-chat-unread.png',
        ).writeAsBytes(data!.buffer.asUint8List());
        image.dispose();
      });
      expect(layoutError, isNull);
      await t.pumpWidget(const SizedBox());
      attention.dispose();
    },
  );
  testWidgets(
    'customer text alerts are silent only on the visible pharmacist hub',
    (t) async {
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      final nav = GlobalKey<NavigatorState>();
      final active = ValueNotifier(true);
      await t.pumpWidget(
        MaterialApp(
          navigatorKey: nav,
          navigatorObservers: [consultationRouteObserver],
          home: ValueListenableBuilder<bool>(
            valueListenable: active,
            builder: (_, value, _) => CustomerTabActivity(
              active: value,
              child: S31ConsultationDirectory(
                repository: hub.HubRepository(),
                bookings: HubBookings(),
                eligibility: HubEligibility(),
              ),
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(customerTextOnPharmacistTab(push()), true);
      expect(customerTextOnPharmacistTab(push(role: 'PHARMACIST')), false);
      for (final type in [
        'CONSULTATION_STATE',
        'CONSULTATION_PENDING',
        'BOOKING_DUE',
        'INCOMING_CALL',
      ]) {
        expect(customerTextOnPharmacistTab(push(type: type)), false);
      }
      active.value = false;
      await t.pumpAndSettle();
      expect(customerTextOnPharmacistTab(push()), false);
      active.value = true;
      await t.pumpAndSettle();
      expect(customerTextOnPharmacistTab(push()), true);
      nav.currentState!.push(
        MaterialPageRoute<void>(
          builder: (_) => const Scaffold(body: Text('Other page')),
        ),
      );
      await t.pumpAndSettle();
      expect(customerTextOnPharmacistTab(push()), false);
      nav.currentState!.pop();
      await t.pumpAndSettle();
      expect(customerTextOnPharmacistTab(push()), true);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await t.pump();
      expect(customerTextOnPharmacistTab(push()), false);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await t.pump();
      expect(customerTextOnPharmacistTab(push()), true);
      await t.pumpWidget(const SizedBox());
      expect(customerTextOnPharmacistTab(push()), false);
      active.dispose();
    },
  );
}
