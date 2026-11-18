// DFOI-375: lượt gọi thử trên hub S31 — còn lượt / khoá / hết hạn / không có.
import 'package:drfamilyoi_mobile_pharmacist/features/auth/phone_screens.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/call_quota.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/consultation_eligibility.dart';
import 'package:drfamilyoi_mobile_pharmacist/screens/consultation/consultation_hub.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

import 'consultation_hub_loading_test.dart' show Plans;
import 'dfoi_297_test.dart' as hub;
import 'hub_fakes.dart';

class Trials implements TrialOfferReader {
  TrialOffer value;
  int reads = 0;
  Trials(this.value);
  @override
  Future<TrialOffer> read() async {
    reads++;
    return value;
  }
}

TrialOffer offer({required bool phone, int trial = 0, DateTime? ends}) =>
    TrialOffer(
      phoneVerified: phone,
      quota: CallQuota(
        source: trial > 0 ? CallSource.trial : CallSource.none,
        trialRemaining: trial,
        trialExpiresAt: trial > 0 ? ends : null,
      ),
    );

Future<void> open(WidgetTester t, Trials trials, {String? s61Arg}) async {
  await t.pumpWidget(
    MaterialApp(
      home: S31ConsultationDirectory(
        repository: hub.HubRepository(),
        subscriptions: Plans('FREE'),
        bookings: HubBookings(),
        eligibility: HubEligibility()
          ..value = const ConsultationCoverage.uncovered(),
        trialOffers: trials,
      ),
      onGenerateRoute: (settings) => MaterialPageRoute(
        settings: settings,
        builder: (c) => Scaffold(
          body: Column(
            children: [
              Text('S61 ${settings.name} ${settings.arguments}'),
              TextButton(
                onPressed: () => Navigator.of(c).pop(),
                child: const Text('verified'),
              ),
            ],
          ),
        ),
      ),
    ),
  );
  await t.pumpAndSettle();
}

void main() {
  GoogleFonts.config.allowRuntimeFetching = false;

  group('TrialOffer', () {
    test('available while calls remain, label has dd/MM expiry', () {
      final o = offer(phone: true, trial: 3, ends: DateTime(2026, 12, 9, 10));
      expect(o.view, TrialView.available);
      expect(o.label, 'Còn 3 lượt gọi thử · hết hạn 09/12');
    });
    test('127: no-expiry pot (9999-12-31) → label without expiry', () {
      final o = offer(phone: true, trial: 1, ends: DateTime.utc(9999, 12, 30, 17));
      expect(o.label, 'Còn 1 lượt gọi thử');
    });
    test('no verified phone and no calls → locked (AC3)', () {
      expect(offer(phone: false).view, TrialView.locked);
    });
    test(
      'verified phone with 0 calls → hidden (AC2 used number, AC6 expired/used)',
      () {
        expect(offer(phone: true).view, TrialView.hidden);
      },
    );
    test('reads my_call_quota JSON as the server returns it', () {
      final q = CallQuota.fromJson({
        'source': 'TRIAL',
        'trialRemaining': 2,
        'trialExpiresAt': '2026-12-07T17:08:25.53564+00:00',
        'maxCallMinutes': 5,
      });
      expect(
        TrialOffer(phoneVerified: true, quota: q).view,
        TrialView.available,
      );
      expect(q.trialExpiresAt!.isUtc, isFalse);
    });
  });

  testWidgets('hub shows trial balance and expiry', (t) async {
    await open(
      t,
      Trials(offer(phone: true, trial: 3, ends: DateTime(2026, 12, 9, 10))),
    );
    expect(find.text('Còn 3 lượt gọi thử · hết hạn 09/12'), findsOneWidget);
    expect(find.byKey(const ValueKey('hub-trial-locked')), findsNothing);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets(
    'locked trial opens S61 in add mode and re-reads when it returns',
    (t) async {
      final trials = Trials(offer(phone: false));
      await open(t, trials);
      expect(find.byKey(const ValueKey('hub-trial-locked')), findsOneWidget);
      expect(find.text('Lượt gọi thử đang khoá'), findsOneWidget);
      expect(find.byKey(const ValueKey('hub-trial')), findsNothing);
      final before = trials.reads;
      await t.tap(find.text('Xác thực số điện thoại'));
      await t.pumpAndSettle();
      expect(find.text('S61 s61 add'), findsOneWidget);
      trials.value = offer(
        phone: true,
        trial: 3,
        ends: DateTime(2026, 12, 9, 10),
      );
      await t.tap(find.text('verified'));
      await t.pumpAndSettle();
      expect(trials.reads, greaterThan(before));
      expect(find.byKey(const ValueKey('hub-trial-locked')), findsNothing);
      expect(find.text('Còn 3 lượt gọi thử · hết hạn 09/12'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
    },
  );

  testWidgets('expired or used trial is not shown (AC6)', (t) async {
    await open(t, Trials(offer(phone: true)));
    expect(find.byKey(const ValueKey('hub-trial')), findsNothing);
    expect(find.byKey(const ValueKey('hub-trial-locked')), findsNothing);
    expect(find.textContaining('lượt gọi thử'), findsNothing);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('trial read failure shows nothing, hub still loads', (t) async {
    await t.pumpWidget(
      MaterialApp(
        home: S31ConsultationDirectory(
          repository: hub.HubRepository(),
          subscriptions: Plans('FREE'),
          bookings: HubBookings(),
          eligibility: HubEligibility(),
          trialOffers: _Failing(),
        ),
      ),
    );
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('hub-loaded')), findsOneWidget);
    expect(find.textContaining('lượt gọi thử'), findsNothing);
    expect(find.byKey(const ValueKey('hub-trial-locked')), findsNothing);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('S61 add mode says "Thêm số điện thoại" and SMS', (t) async {
    await t.pumpWidget(
      MaterialApp(
        onGenerateRoute: (s) => MaterialPageRoute(
          settings: const RouteSettings(name: 's61', arguments: 'add'),
          builder: (_) => const S61ChangePhone(),
        ),
      ),
    );
    await t.pumpAndSettle();
    expect(find.text('Thêm số điện thoại'), findsOneWidget);
    expect(find.textContaining('qua SMS'), findsOneWidget);
    expect(find.textContaining('Zalo'), findsNothing);
    expect(find.textContaining('Số hiện tại vẫn giữ nguyên'), findsNothing);
  });

  testWidgets('S60 change returns to the screen that opened S61', (t) async {
    final key = GlobalKey<NavigatorState>();
    await t.pumpWidget(
      MaterialApp(
        navigatorKey: key,
        home: const Text('hub'),
        onGenerateRoute: (s) => MaterialPageRoute(
          settings: s,
          builder: (_) => Text('route ${s.name}'),
        ),
      ),
    );
    key.currentState!
      ..pushNamed('s31')
      ..pushNamed('s61')
      ..pushNamed('s60');
    await t.pumpAndSettle();
    key.currentState!.popUntil(leavesPhoneChange);
    await t.pumpAndSettle();
    expect(find.text('route s31'), findsOneWidget);
  });
}

class _Failing implements TrialOfferReader {
  @override
  Future<TrialOffer> read() async => throw StateError('098 missing');
}
