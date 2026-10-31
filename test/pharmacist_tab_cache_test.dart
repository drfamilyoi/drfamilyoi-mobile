import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:drfamilyoi_mobile_pharmacist/pharmacist/tab_shell.dart';
import 'package:drfamilyoi_mobile_pharmacist/pharmacist/design.dart'
    show goTab, PScreen, PharmTabBar;
import 'package:drfamilyoi_mobile_pharmacist/pharmacist/screens/bookings.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/booking_api.dart';
import 'booking_test.dart' as f;
import 'package:drfamilyoi_mobile_pharmacist/pharmacist/app.dart';
import 'package:drfamilyoi_mobile_pharmacist/pharmacist/data/session.dart';
import 'package:drfamilyoi_mobile_pharmacist/pharmacist/screens/earnings.dart';
import 'package:drfamilyoi_mobile_pharmacist/pharmacist/data/earnings_repo.dart';

class HeldBookings extends f.FakeBookings {
  Completer<void>? hold;
  @override
  Future<BookingList> list({
    BookingStatus? status,
    String sort = 'startsAt',
  }) async {
    await hold?.future;
    return super.list(status: status, sort: sort);
  }
}

class Probe extends StatefulWidget {
  final String route;
  final Map<String, int> loads;
  const Probe(this.route, this.loads, {super.key});
  @override
  State<Probe> createState() => _ProbeState();
}

class _ProbeState extends State<Probe> {
  late final input = TextEditingController();
  @override
  void initState() {
    super.initState();
    widget.loads.update(widget.route, (v) => v + 1, ifAbsent: () => 1);
  }

  @override
  void dispose() {
    input.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Column(
      children: [
        TextField(key: ValueKey('input-${widget.route}'), controller: input),
        for (final route in pharmacistTabRoutes)
          TextButton(
            onPressed: () => goTab(context, route),
            child: Text('tab-$route'),
          ),
        Expanded(
          child: ListView(
            children: [for (var i = 0; i < 60; i++) Text('row-$i')],
          ),
        ),
      ],
    ),
  );
}

void main() {
  GoogleFonts.config.allowRuntimeFetching = false;
  testWidgets(
    'one fixed navigation bar stays still during page slides and refreshes the active page',
    (tester) async {
      final observer = RouteObserver<ModalRoute<dynamic>>();
      final reads = <String, int>{};
      await tester.pumpWidget(
        MaterialApp(
          navigatorObservers: [observer],
          home: PharmacistTabShell(
            initialRoute: 'p11',
            observer: observer,
            bottomNavigationBuilder: (_, route) => PharmTabBar(active: route),
            builderFor: (route) =>
                (_) => PScreen(
                  onRefresh: () async {
                    reads.update(route, (v) => v + 1, ifAbsent: () => 1);
                  },
                  body: Text('fixed-page-$route'),
                  bottom: PharmTabBar(active: route),
                ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(PharmTabBar), findsOneWidget);
      final bar = tester.getRect(find.byType(PharmTabBar));
      final drag = await tester.startGesture(
        tester.getCenter(find.byType(SingleChildScrollView)),
      );
      await drag.moveBy(const Offset(-30, 0));
      await tester.pump();
      await drag.moveBy(const Offset(-240, 0));
      await tester.pump();
      final pager = tester.widget<PageView>(find.byType(PageView)).controller!;
      expect(pager.page, greaterThan(0));
      expect(pager.page, lessThan(1));
      expect(find.byType(PharmTabBar), findsOneWidget);
      expect(tester.getRect(find.byType(PharmTabBar)), bar);
      await drag.moveBy(const Offset(-300, 0));
      await drag.up();
      await tester.pumpAndSettle();
      expect(
        tester.widget<PharmTabBar>(find.byType(PharmTabBar)).active,
        'p17',
      );
      expect(tester.getRect(find.byType(PharmTabBar)), bar);
      await tester.dragFrom(
        tester.getCenter(find.byType(PharmTabBar)),
        const Offset(0, 200),
      );
      await tester.pumpAndSettle();
      expect(reads, {'p17': 1});
      await tester.tap(find.bySemanticsLabel('Thu nhập'));
      await tester.pumpAndSettle();
      expect(
        tester.widget<PharmTabBar>(find.byType(PharmTabBar)).active,
        'p29',
      );
      expect(find.text('fixed-page-p29'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    },
  );
  testWidgets('tabs slide during drag and animate when tapped', (tester) async {
    final observer = RouteObserver<ModalRoute<dynamic>>();
    await tester.pumpWidget(
      MaterialApp(
        navigatorObservers: [observer],
        home: PharmacistTabShell(
          initialRoute: 'p11',
          observer: observer,
          builderFor: (route) =>
              (_) => Probe(route, {}),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final pager = tester.widget<PageView>(find.byType(PageView)).controller!;
    final drag = await tester.startGesture(
      tester.getCenter(find.byType(ListView)),
    );
    await drag.moveBy(const Offset(-30, 0));
    await tester.pump();
    await drag.moveBy(const Offset(-240, 0));
    await tester.pump();
    expect(pager.page, greaterThan(0));
    expect(pager.page, lessThan(1));
    await drag.moveBy(const Offset(-300, 0));
    await drag.up();
    await tester.pumpAndSettle();
    expect(pager.page, 1);
    await tester.tap(find.text('tab-p46'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(pager.page, greaterThan(1));
    expect(pager.page, lessThan(2));
    await tester.pumpAndSettle();
    expect(pager.page, 2);
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets('tab swiping and full-page pull refresh coexist', (tester) async {
    var reads = 0;
    final observer = RouteObserver<ModalRoute<dynamic>>();
    await tester.pumpWidget(
      MaterialApp(
        navigatorObservers: [observer],
        home: PharmacistTabShell(
          initialRoute: 'p11',
          observer: observer,
          builderFor: (route) =>
              (_) => PScreen(
                top: SizedBox(height: 60, child: Text('header-$route')),
                onRefresh: () async {
                  reads++;
                },
                body: Text('page-$route'),
              ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.drag(
      find.byType(SingleChildScrollView),
      const Offset(-600, 0),
    );
    await tester.pumpAndSettle();
    expect(find.text('page-p17'), findsOneWidget);
    await tester.drag(find.byType(SingleChildScrollView), const Offset(0, 400));
    await tester.pumpAndSettle();
    expect(reads, 1);
    expect(find.text('page-p17'), findsOneWidget);
    await tester.drag(find.text('header-p17'), const Offset(0, 200));
    await tester.pumpAndSettle();
    expect(reads, 2);
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets(
    'horizontal swipes follow tab order, retain state and stop at edges',
    (tester) async {
      final loads = <String, int>{};
      final observer = RouteObserver<ModalRoute<dynamic>>();
      await tester.pumpWidget(
        MaterialApp(
          navigatorObservers: [observer],
          home: PharmacistTabShell(
            initialRoute: 'p11',
            observer: observer,
            builderFor: (route) =>
                (_) => Probe(route, loads),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('input-p11')),
        'keep me',
      );
      Future<void> swipe(double dx) async {
        await tester.drag(find.byType(ListView), Offset(dx, 0));
        await tester.pumpAndSettle();
      }

      await swipe(600);
      expect(find.byKey(const ValueKey('input-p11')), findsOneWidget);
      for (final route in ['p17', 'p46', 'p29', 'p07']) {
        await swipe(-600);
        expect(find.byKey(ValueKey('input-$route')), findsOneWidget);
      }
      await swipe(-600);
      expect(find.byKey(const ValueKey('input-p07')), findsOneWidget);
      for (final route in ['p29', 'p46', 'p17', 'p11']) {
        await swipe(600);
        expect(find.byKey(ValueKey('input-$route')), findsOneWidget);
      }
      expect(
        tester
            .widget<TextField>(find.byKey(const ValueKey('input-p11')))
            .controller!
            .text,
        'keep me',
      );
      expect(loads.values, everyElement(1));
      await tester.drag(find.byType(ListView), const Offset(0, -200));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('input-p11')), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'earnings stay visible through slow or failed refresh, then update',
    (tester) async {
      final month = DateTime(2026, 10);
      EarningsSnapshot data = (
        earnings: [Earning(id: 's1', kind: 'CONSULTATION', amountVnd: 60000, earnedMonth: month, createdAt: month)],
        payouts: <Payout>[],
        rate: 0.3,
        bankLast4: '6789'
      );
      Completer<EarningsSnapshot>? held;
      final observer = RouteObserver<ModalRoute<dynamic>>();
      await tester.pumpWidget(
        MaterialApp(
          navigatorObservers: [observer],
          home: PharmacistTabShell(
            initialRoute: 'p29',
            observer: observer,
            builderFor: (route) =>
                (_) => route == 'p29'
                ? P29Earnings(
                    load: () async => held == null ? data : held.future,
                  )
                : Probe(route, {}),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('60.000', findRichText: true), findsWidgets);
      await tester.tap(find.bySemanticsLabel('Ca trực'));
      await tester.pumpAndSettle();
      held = Completer<EarningsSnapshot>();
      await tester.tap(find.text('tab-p29'));
      await tester.pumpAndSettle();
      expect(find.textContaining('60.000', findRichText: true), findsWidgets);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      held.completeError(StateError('network offline'));
      await tester.pumpAndSettle();
      expect(find.textContaining('60.000', findRichText: true), findsWidgets);
      held = null;
      data = (
        earnings: <Earning>[],
        payouts: <Payout>[],
        rate: 0.3,
        bankLast4: '6789'
      );
      await tester.pump(const Duration(seconds: 30));
      await tester.pumpAndSettle();
      expect(find.textContaining('60.000', findRichText: true), findsNothing);
      expect(find.textContaining('0 đ', findRichText: true), findsWidgets);
      await tester.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'production app retains tabs and discards them on account change',
    (tester) async {
      final loads = <String, int>{};
      final originalDuty = kRoutes['p11']!, originalEarnings = kRoutes['p29']!;
      final oldSession = currentSession.value;
      addTearDown(() {
        kRoutes['p11'] = originalDuty;
        kRoutes['p29'] = originalEarnings;
        currentSession.value = oldSession;
      });
      kRoutes['p11'] = (_) => Probe('p11', loads);
      kRoutes['p29'] = (_) => Probe('p29', loads);
      currentSession.value = const PharmSession(
        stage: PharmStage.approved,
        userId: 'first',
      );
      await tester.pumpWidget(const PharmacistApp());
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('input-p11')),
        'private draft',
      );
      await tester.tap(find.text('tab-p29'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('tab-p11'));
      await tester.pumpAndSettle();
      expect(loads, {'p11': 1, 'p29': 1});
      expect(
        tester
            .widget<TextField>(find.byKey(const ValueKey('input-p11')))
            .controller!
            .text,
        'private draft',
      );
      currentSession.value = const PharmSession(
        stage: PharmStage.approved,
        userId: 'second',
      );
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<TextField>(find.byKey(const ValueKey('input-p11')))
            .controller!
            .text,
        isEmpty,
      );
      expect(loads['p11'], 2);
      await tester.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'tab switches retain each visited page, input and scroll position',
    (tester) async {
      final loads = <String, int>{};
      final observer = RouteObserver<ModalRoute<dynamic>>();
      await tester.pumpWidget(
        MaterialApp(
          navigatorObservers: [observer],
          home: PharmacistTabShell(
            initialRoute: 'p11',
            observer: observer,
            builderFor: (route) =>
                (_) => Probe(route, loads),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(loads, {'p11': 1});
      await tester.enterText(
        find.byKey(const ValueKey('input-p11')),
        'keep draft',
      );
      await tester.drag(find.byType(ListView), const Offset(0, -300));
      await tester.pumpAndSettle();
      final offset = tester
          .state<ScrollableState>(find.byType(Scrollable).last)
          .position
          .pixels;
      for (final route in ['p17', 'p46', 'p29', 'p11']) {
        await tester.tap(find.text('tab-$route'));
        await tester.pumpAndSettle();
      }
      expect(loads, {'p11': 1, 'p17': 1, 'p46': 1, 'p29': 1});
      expect(
        tester
            .widget<TextField>(find.byKey(const ValueKey('input-p11')))
            .controller!
            .text,
        'keep draft',
      );
      expect(
        tester
            .state<ScrollableState>(find.byType(Scrollable).last)
            .position
            .pixels,
        offset,
      );
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'bookings keep selected filter and rows while a reveal check waits',
    (tester) async {
      final repo = HeldBookings()..items = [f.booking(BookingStatus.confirmed)];
      final observer = RouteObserver<ModalRoute<dynamic>>();
      await tester.pumpWidget(
        MaterialApp(
          navigatorObservers: [observer],
          home: PharmacistTabShell(
            initialRoute: 'p46',
            observer: observer,
            builderFor: (route) =>
                (_) => route == 'p46'
                ? P46Appointments(repository: repo)
                : Probe(route, {}),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Đã xác nhận'));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('booking-${f.bookingId}')),
        findsOneWidget,
      );
      await tester.tap(find.bySemanticsLabel('Ca trực'));
      await tester.pumpAndSettle();
      final reads = repo.lists.length;
      await tester.pump(const Duration(seconds: 31));
      expect(repo.lists.length, reads, reason: 'hidden tabs do not poll');
      repo.hold = Completer<void>();
      await tester.tap(find.text('tab-p46'));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('booking-${f.bookingId}')),
        findsOneWidget,
      );
      expect(find.byType(CircularProgressIndicator), findsNothing);
      repo.items = [];
      repo.hold!.complete();
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('booking-${f.bookingId}')),
        findsNothing,
      );
      expect(repo.lists.last.$1, BookingStatus.requested);
      expect(repo.lists[repo.lists.length - 2].$1, BookingStatus.confirmed);
      await tester.pumpWidget(const SizedBox());
    },
  );
}
