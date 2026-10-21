import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/booking_api.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/consultation_eligibility.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/consultation_models.dart';
import 'package:drfamilyoi_mobile_pharmacist/screens/consultation/booking_views.dart';
import 'booking_test.dart' as b;
import 'consultation_test.dart' as f;
import 'dfoi_297_test.dart' as hub;
import 'dfoi_300_test.dart' as views;
import 'hub_fakes.dart';

class SlowSlots extends b.FakeBookings {
  Completer<BookingSlots>? held;
  bool fail = false;
  @override
  Future<BookingSlots> slots(String id) async {
    if (fail) throw const ConsultationFailure(0, 0);
    return held == null ? super.slots(id) : held!.future;
  }
}

void main() {
  GoogleFonts.config.allowRuntimeFetching = false;
  final loading = find.byKey(const ValueKey('booking-form-loading'));
  testWidgets(
    'hub booking navigates immediately without waiting for eligibility',
    (t) async {
      final coverage = HubEligibility();
      await hub.start(t, hub.HubRepository(), coverage: coverage);
      final reads = coverage.reads;
      coverage.held = Completer<ConsultationCoverage>();
      await hub.tap(t, find.byKey(ValueKey('book-${f.pharmacist}')));
      expect(find.text('route:s55'), findsOneWidget);
      expect(coverage.reads, reads);
      final context = t.element(find.text('route:s55'));
      expect(
        (ModalRoute.of(context)!.settings.arguments as BookingPharmacist)
            .requireCoverage,
        true,
      );
      await hub.stop(t);
    },
  );
  testWidgets(
    'skeleton waits for both slots and coverage, with no fields or progress line',
    (t) async {
      final repo = SlowSlots()..held = Completer<BookingSlots>();
      final coverage = HubEligibility()
        ..held = Completer<ConsultationCoverage>();
      await t.pumpWidget(
        views.screenApp(
          S55BookingForm(repository: repo, eligibility: coverage),
          route: 's55',
          args: const BookingPharmacist(f.pharmacist, 'DS Hoang Mai'),
        ),
      );
      await t.pump();
      expect(loading, findsOneWidget);
      expect(find.text('Đặt lịch tư vấn'), findsOneWidget);
      expect(find.byType(TextField), findsNothing);
      expect(find.byType(LinearProgressIndicator), findsNothing);
      repo.held!.complete(await b.FakeBookings().slots(f.pharmacist));
      await t.pump();
      expect(loading, findsOneWidget);
      coverage.held!.complete(coverage.value);
      await t.pumpAndSettle();
      expect(loading, findsNothing);
      expect(find.text('11:00'), findsOneWidget);
      expect(find.byType(TextField), findsNWidgets(2));
      await t.enterText(find.byType(TextField).first, 'Keep my question');
      repo.held = Completer<BookingSlots>();
      // Calling the same RefreshIndicator callback as a downward swipe.
      final refresh = t
          .widget<RefreshIndicator>(find.byType(RefreshIndicator))
          .onRefresh();
      await t.pump();
      expect(loading, findsOneWidget);
      repo.held!.complete(await b.FakeBookings().slots(f.pharmacist));
      await refresh;
      await t.pumpAndSettle();
      expect(find.text('Keep my question'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
    },
  );
  testWidgets('slots failure ends skeleton and retry returns to skeleton', (
    t,
  ) async {
    final repo = SlowSlots()..fail = true;
    await t.pumpWidget(
      views.screenApp(
        S55BookingForm(repository: repo, eligibility: HubEligibility()),
        route: 's55',
        args: const BookingPharmacist(f.pharmacist, 'DS'),
      ),
    );
    await t.pumpAndSettle();
    expect(loading, findsNothing);
    expect(find.text('Thử lại'), findsOneWidget);
    repo.fail = false;
    repo.held = Completer<BookingSlots>();
    await t.tap(find.text('Thử lại'));
    await t.pump();
    expect(loading, findsOneWidget);
    repo.held!.complete(await b.FakeBookings().slots(f.pharmacist));
    await t.pumpAndSettle();
    expect(loading, findsNothing);
    expect(find.text('11:00'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });
  testWidgets(
    'booking entry redirects uncovered to plans and unknown access offers retry',
    (t) async {
      final coverage = HubEligibility()
        ..held = Completer<ConsultationCoverage>();
      await t.pumpWidget(
        views.screenApp(
          S55BookingForm(repository: b.FakeBookings(), eligibility: coverage),
          route: 's55',
          args: const BookingPharmacist(
            f.pharmacist,
            'DS',
            requireCoverage: true,
          ),
        ),
      );
      await t.pump();
      expect(loading, findsOneWidget);
      coverage.held!.complete(const ConsultationCoverage.uncovered());
      await t.pumpAndSettle();
      expect(find.text('route:s39'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
      coverage.held = null;
      coverage.value = const ConsultationCoverage.unavailable();
      await t.pumpWidget(
        views.screenApp(
          S55BookingForm(repository: b.FakeBookings(), eligibility: coverage),
          route: 's55',
          args: const BookingPharmacist(
            f.pharmacist,
            'DS',
            requireCoverage: true,
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(find.text('Không thể kết nối máy chủ'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('booking-connection-retry')),
        findsOneWidget,
      );
      expect(find.byType(TextField), findsNothing);
      expect(find.text('route:s39'), findsNothing);
      final reads = coverage.reads;
      coverage.value = ConsultationCoverage.covered(
        'OWN',
        'GOLD',
        DateTime.utc(2027),
      );
      await t.tap(find.byKey(const ValueKey('booking-connection-retry')));
      await t.pumpAndSettle();
      expect(coverage.reads, reads + 1);
      expect(find.text('Không thể kết nối máy chủ'), findsNothing);
      expect(find.byType(TextField), findsNWidgets(2));
      await t.pumpWidget(const SizedBox());
    },
  );
  testWidgets('booking skeleton fits narrow screen at enlarged text scale', (
    t,
  ) async {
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
    });
    await t.runAsync(() async {
      final loader = FontLoader(
        'packages/phosphoricons_flutter/PhosphorDuotone',
      );
      loader.addFont(
        rootBundle.load(
          'packages/phosphoricons_flutter/lib/fonts/Phosphor-Duotone.ttf',
        ),
      );
      await loader.load();
    });
    t.view.physicalSize = const Size(360, 800);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    final key = GlobalKey();
    final coverage = HubEligibility()..held = Completer<ConsultationCoverage>();
    await t.pumpWidget(
      views.screenApp(
        S55BookingForm(repository: b.FakeBookings(), eligibility: coverage),
        route: 's55',
        args: const BookingPharmacist(f.pharmacist, 'DS'),
        scale: 1.3,
        capture: key,
      ),
    );
    await t.pumpAndSettle();
    expect(loading, findsOneWidget);
    expect(t.takeException(), isNull);
    final boundary =
        key.currentContext!.findRenderObject() as RenderRepaintBoundary;
    await t.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: 2);
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      await File(
        'build/booking-skeleton.png',
      ).writeAsBytes(data!.buffer.asUint8List());
      image.dispose();
    });
    coverage.held!.complete(const ConsultationCoverage.unavailable());
    await t.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('booking-connection-error')),
      findsOneWidget,
    );
    expect(t.takeException(), isNull);
    await t.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: 2);
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      await File(
        'build/booking-connection-error.png',
      ).writeAsBytes(data!.buffer.asUint8List());
      image.dispose();
    });
    await t.pumpWidget(const SizedBox());
  });
}
