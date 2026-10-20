import 'dart:async';

import 'package:drfamilyoi_mobile_pharmacist/features/consultation/consultation_eligibility.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/subscription/subscription_api.dart';
import 'package:drfamilyoi_mobile_pharmacist/prototype/design.dart';
import 'package:drfamilyoi_mobile_pharmacist/screens/consultation/consultation_hub.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

import 'dfoi_297_test.dart' as hub;
import 'hub_fakes.dart';

class Plans extends SubscriptionApi {
  final String code;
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
  testWidgets(
    'first load has form-shaped hub skeleton and no fake count or empty list',
    (t) async {
      final repo = hub.HubRepository()..holdDirectory = Completer<void>();
      await open(t, repo, Plans('GOLD'), covered: true);
      expect(find.byKey(const ValueKey('hub-loading')), findsOneWidget);
      expect(find.text('0 ĐANG TRỰC'), findsNothing);
      expect(find.textContaining('Không có dược sĩ phù hợp'), findsNothing);
      repo.holdDirectory!.complete();
      await t.pump();
      await t.pump(const Duration(milliseconds: 140));
      expect(find.byKey(const ValueKey('hub-loading')), findsOneWidget);
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('hub-loading')), findsNothing);
      expect(find.byKey(const ValueKey('hub-loaded')), findsOneWidget);
      repo.holdDirectory = Completer<void>();
      await t.drag(find.byType(ListView), const Offset(0, 350));
      await t.pump(const Duration(seconds: 1));
      expect(find.byKey(const ValueKey('hub-loading')), findsNothing);
      expect(find.byKey(const ValueKey('hub-loaded')), findsOneWidget);
      repo.holdDirectory!.complete();
      await t.pumpAndSettle();
      await t.pumpWidget(const SizedBox());
    },
  );

  for (final (code, label, background) in [
    ('GOLD', 'Gold Health', const Color(0xFFF7EFDD)),
    ('FAMILY', 'Gia đình', const Color(0xFFEEE1D5)),
    ('FREE', 'Miễn phí', T.n200),
  ]) {
    testWidgets(
      '$code uses correct badge while preserving consultation eligibility',
      (t) async {
        await open(
          t,
          hub.HubRepository(),
          Plans(code),
          covered: code == 'GOLD',
        );
        await t.pumpAndSettle();
        final badge = t.widget<Tag>(
          find.byKey(const ValueKey('hub-plan-badge')),
        );
        expect(badge.text, label);
        expect(badge.bg, background);
        expect(
          find.text('Xem các gói'),
          code == 'GOLD' ? findsNothing : findsOneWidget,
        );
        await t.pumpWidget(const SizedBox());
      },
    );
  }

  testWidgets(
    'unknown membership never flashes Free and failed refresh retains Gold',
    (t) async {
      final plans = Plans('GOLD')..held = Completer<List<Subscription>>();
      await open(t, hub.HubRepository(), plans, covered: true);
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('hub-plan-badge')), findsNothing);
      plans.held!.complete([
        Subscription('GOLD', DateTime.utc(2020), DateTime.utc(2030)),
      ]);
      plans.held = null;
      await t.pumpAndSettle();
      plans.fail = true;
      await t.drag(find.byType(ListView), const Offset(0, 350));
      await t.pumpAndSettle();
      expect(
        t.widget<Tag>(find.byKey(const ValueKey('hub-plan-badge'))).text,
        'Gold Health',
      );
      await t.pumpWidget(const SizedBox());
    },
  );
}
