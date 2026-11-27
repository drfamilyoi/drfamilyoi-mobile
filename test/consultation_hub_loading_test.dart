import 'dart:async';

import 'package:drfamilyoi_mobile_pharmacist/features/consultation/consultation_eligibility.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/consultation_models.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/settings/text_size.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/subscription/subscription_api.dart';
import 'package:drfamilyoi_mobile_pharmacist/prototype/design.dart';
import 'package:drfamilyoi_mobile_pharmacist/screens/consultation/consultation_hub.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'consultation_test.dart' as fixtures;
import 'dfoi_297_test.dart' as hub;
import 'hub_fakes.dart';

class Plans extends SubscriptionApi {
  String code;
  Completer<List<Subscription>>? held;
  bool fail = false;
  Plans(this.code);
  @override
  Future<List<SubscriptionPackage>> packages() async => [
    for (final (index, code) in ['FREE', 'FAMILY', 'GOLD'].indexed)
      SubscriptionPackage(
        code: code,
        name: code,
        priceVnd: 0,
        groupCapacity: 1,
        includesConsultation: code == 'GOLD',
        sort: index,
      ),
  ];
  @override
  Future<List<Subscription>> subscriptions() async {
    if (fail) throw StateError('test plan unavailable');
    if (held != null) return held!.future;
    return code == 'FREE'
        ? []
        : [Subscription(code, DateTime.utc(2020), DateTime.utc(2030))];
  }
}

Future<void> open(
  WidgetTester t,
  hub.HubRepository repo,
  Plans plans, {
  bool covered = false,
}) async {
  await t.pumpWidget(
    MaterialApp(
      home: S31ConsultationDirectory(
        repository: repo,
        subscriptions: plans,
        bookings: HubBookings(),
        eligibility: covered
            ? HubEligibility()
            : (HubEligibility()
                ..value = const ConsultationCoverage.uncovered()),
      ),
    ),
  );
  await t.pump();
}

void main() {
  GoogleFonts.config.allowRuntimeFetching = false;
  for (final size in [TextSize.normal, TextSize.large]) {
    testWidgets('S31 separates the actions at ${size.name} text size', (
      t,
    ) async {
      SharedPreferences.setMockInitialValues({'text_size_v1': size.name});
      final previous = textSize.value;
      addTearDown(() => textSize.value = previous);
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(414, 896);
      addTearDown(t.view.reset);
      await t.pumpWidget(
        MaterialApp(
          theme: appTheme().copyWith(platform: TargetPlatform.iOS),
          builder: (context, child) => TextSizeLayer(child: child!),
          home: S31ConsultationDirectory(
            repository: hub.HubRepository(),
            subscriptions: Plans('GOLD'),
            bookings: HubBookings(),
            eligibility: HubEligibility(),
          ),
        ),
      );
      await t.pumpAndSettle();

      final message = find.byKey(
        const ValueKey('message-${fixtures.pharmacist}'),
      );
      final call = find.byKey(const ValueKey('call-${fixtures.pharmacist}'));
      final book = find.byKey(const ValueKey('book-${fixtures.pharmacist}'));
      final card = find.byKey(
        const ValueKey('pharmacist-${fixtures.pharmacist}'),
      );
      await t.scrollUntilVisible(
        book,
        200,
        scrollable: find.byType(Scrollable).last,
      );
      await t.pumpAndSettle();

      expect(
        t.getSize(card).width,
        lessThan(210),
        reason: 'Exercise the narrow two-column card',
      );
      expect(
        MediaQuery.textScalerOf(t.element(message)).scale(16),
        closeTo(16 * size.factor, 0.001),
      );
      expect(t.widget(message), isA<FilledButton>());
      expect(t.widget(call), isA<OutlinedButton>());
      expect(t.widget(book), isA<TextButton>());
      expect(t.getTopLeft(call).dy - t.getBottomLeft(message).dy, 8);
      expect(t.getTopLeft(book).dy - t.getBottomLeft(call).dy, 4);
      for (final (button, label) in [
        (message, 'Nhắn ngay'),
        (call, 'Gọi ngay'),
        (book, 'Đặt lịch'),
      ]) {
        expect(t.getSize(button).height, greaterThanOrEqualTo(48));
        expect(t.getSize(button).width, greaterThanOrEqualTo(48));
        final rendered = t.renderObject<RenderParagraph>(
          find.descendant(of: button, matching: find.text(label)),
        );
        expect(rendered.didExceedMaxLines, isFalse);
        final glyphBounds = rendered.getBoxesForSelection(
          TextSelection(baseOffset: 0, extentOffset: label.length),
        );
        expect(glyphBounds, isNotEmpty);
        expect(
          glyphBounds.every(
            (box) => box.left >= 0 && box.right <= rendered.size.width + .01,
          ),
          isTrue,
        );
      }
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox());
    });
  }

  testWidgets(
    'backend outage shows one retry page and recovers without duplicate reads',
    (t) async {
      final repo = hub.HubRepository()
        ..directoryFailure = const ConsultationFailure(0, 0)
        ..sessionFailure = const ConsultationFailure(0, 0);
      await open(t, repo, Plans('GOLD'), covered: true);
      await t.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('hub-connection-error')),
        findsOneWidget,
      );
      expect(find.text('Không thể kết nối máy chủ'), findsOneWidget);
      expect(find.text('0 đang trực'), findsNothing);
      expect(find.byKey(const ValueKey('hub-loaded')), findsNothing);
      repo.directoryFailure = null;
      repo.sessionFailure = null;
      repo.holdDirectory = Completer<void>();
      final reads = repo.sessionReads;
      await t.ensureVisible(find.byKey(const ValueKey('hub-connection-retry')));
      await t.tap(find.byKey(const ValueKey('hub-connection-retry')));
      await t.pump(const Duration(milliseconds: 350));
      expect(find.text('Đang kết nối…'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('hub-connection-retry')));
      await t.pump();
      expect(repo.sessionReads, reads + 2);
      repo.holdDirectory!.complete();
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('hub-connection-error')), findsNothing);
      expect(find.byKey(const ValueKey('hub-loaded')), findsOneWidget);
      await t.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'cached hub survives outage and pull refresh restores content; partial failures stay local',
    (t) async {
      final repo = hub.HubRepository();
      await open(t, repo, Plans('GOLD'), covered: true);
      await t.pumpAndSettle();
      repo.directoryFailure = const ConsultationFailure(503, 4008);
      repo.sessionFailure = const ConsultationFailure(503, 4008);
      await t.drag(find.byType(CustomScrollView), const Offset(0, 350));
      await t.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('hub-connection-error')),
        findsOneWidget,
      );
      repo.directoryFailure = null;
      repo.sessionFailure = null;
      await t.drag(find.byType(CustomScrollView), const Offset(0, 350));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('hub-loaded')), findsOneWidget);
      repo.directoryFailure = const ConsultationFailure(503, 4008);
      await t.drag(find.byType(CustomScrollView), const Offset(0, 350));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('hub-connection-error')), findsNothing);
      expect(
        find.text('Chưa cập nhật được danh sách dược sĩ.'),
        findsOneWidget,
      );
      await t.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'first load has form-shaped hub skeleton and no fake count or empty list',
    (t) async {
      final repo = hub.HubRepository()..holdDirectory = Completer<void>();
      await open(t, repo, Plans('GOLD'), covered: true);
      expect(find.byKey(const ValueKey('hub-loading')), findsOneWidget);
      expect(find.text('0 đang trực'), findsNothing);
      expect(find.textContaining('Không có dược sĩ phù hợp'), findsNothing);
      repo.holdDirectory!.complete();
      await t.pump();
      await t.pump(const Duration(milliseconds: 140));
      expect(find.byKey(const ValueKey('hub-loading')), findsOneWidget);
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('hub-loading')), findsNothing);
      expect(find.byKey(const ValueKey('hub-loaded')), findsOneWidget);
      repo.holdDirectory = Completer<void>();
      await t.drag(find.byType(CustomScrollView), const Offset(0, 350));
      await t.pump(const Duration(seconds: 1));
      await t.pump();
      await t.pump(const Duration(milliseconds: 300));
      expect(find.byKey(const ValueKey('hub-loading')), findsOneWidget);
      expect(find.byType(RefreshProgressIndicator), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('hub-loading')),
          matching: find.byType(CircularProgressIndicator),
        ),
        findsNothing,
      );
      repo.holdDirectory!.complete();
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('hub-loading')), findsNothing);
      expect(find.byKey(const ValueKey('hub-loaded')), findsOneWidget);
      await t.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'quiet tab refresh keeps content while explicit pull uses skeleton',
    (t) async {
      final repo = hub.HubRepository();
      await open(t, repo, Plans('GOLD'), covered: true);
      await t.pumpAndSettle();
      repo.holdDirectory = Completer<void>();
      final dynamic state = t.state(find.byType(S31ConsultationDirectory));
      final Future<void> read = state.refreshTab();
      await t.pump();
      expect(find.byKey(const ValueKey('hub-loading')), findsNothing);
      expect(find.byKey(const ValueKey('hub-loaded')), findsOneWidget);
      repo.holdDirectory!.complete();
      await t.pumpAndSettle();
      await read;
      await t.pumpWidget(const SizedBox());
    },
  );

  for (final (code, label, background) in [
    ('GOLD', 'Sức Khỏe Là Vàng', const Color(0xFFF5E6B3)),
    ('FAMILY', 'Gia Đình Là Số 1', const Color(0xFFDCE1E7)),
    ('FREE', 'Miễn Phí', T.n200),
  ]) {
    testWidgets(
      '$code uses correct badge while preserving consultation eligibility',
      (t) async {
        await open(
          t,
          hub.HubRepository(),
          Plans(code),
        );
        await t.pumpAndSettle();
        final badge = t.widget<Tag>(
          find.byKey(const ValueKey('hub-plan-badge')),
        );
        expect(badge.text, label);
        expect(badge.bg, background);
        expect(find.text('Xem các gói'), findsNothing); // DFOI-308: không còn dải mời nâng cấp
        await t.pumpWidget(const SizedBox());
      },
    );
  }

  testWidgets('consultation actions come before the plan link and share its right edge', (t) async {
    await open(t, hub.HubRepository(), Plans('FREE'));
    await t.pumpAndSettle();
    final instant = t.getRect(find.byKey(const ValueKey('hub-quick-match')));
    final free = t.getRect(find.byKey(const ValueKey('hub-free-consult')));
    final plan = t.getRect(find.widgetWithText(TextButton, 'Xem gói'));
    expect(instant.bottom, lessThan(free.top));
    expect(free.bottom, lessThan(plan.top));
    expect(plan.right, closeTo(instant.right, 0.5));
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('S31 re-reads the plan every 5 s while shown', (t) async {
    final plans = Plans('FREE');
    await open(t, hub.HubRepository(), plans);
    await t.pumpAndSettle();
    String badge() => t.widget<Tag>(find.byKey(const ValueKey('hub-plan-badge'))).text;
    expect(badge(), 'Miễn Phí');
    plans.code = 'GOLD';
    await t.pump(const Duration(seconds: 5));
    await t.pumpAndSettle();
    expect(badge(), 'Sức Khỏe Là Vàng');
    await t.pumpWidget(const SizedBox());
  });

  testWidgets(
    'unknown membership never flashes Free and failed refresh retains the plan',
    (t) async {
      final plans = Plans('FAMILY')..held = Completer<List<Subscription>>();
      await open(t, hub.HubRepository(), plans, covered: true);
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('hub-plan-badge')), findsNothing);
      plans.held!.complete([
        Subscription('FAMILY', DateTime.utc(2020), DateTime.utc(2030)),
      ]);
      plans.held = null;
      await t.pumpAndSettle();
      plans.fail = true;
      await t.drag(find.byType(CustomScrollView), const Offset(0, 350));
      await t.pumpAndSettle();
      expect(
        t.widget<Tag>(find.byKey(const ValueKey('hub-plan-badge'))).text,
        'Gia Đình Là Số 1',
      );
      await t.pumpWidget(const SizedBox());
    },
  );
}
