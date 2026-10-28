import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:drfamilyoi_mobile_pharmacist/pharmacist/design.dart'
    show PScreen;
import 'package:drfamilyoi_mobile_pharmacist/pharmacist/screens/consult_requests.dart';
import 'package:drfamilyoi_mobile_pharmacist/pharmacist/screens/duty.dart';
import 'package:drfamilyoi_mobile_pharmacist/pharmacist/screens/earnings.dart';
import 'package:drfamilyoi_mobile_pharmacist/pharmacist/screens/bookings.dart';
import 'package:drfamilyoi_mobile_pharmacist/pharmacist/screens/profile.dart';
import 'package:drfamilyoi_mobile_pharmacist/pharmacist/data/pharmacist_repo.dart';
import 'package:drfamilyoi_mobile_pharmacist/pharmacist/data/earnings_repo.dart';
import 'consultation_queue_test.dart' as q;
import 'booking_test.dart' as b;

Future<void> start(WidgetTester tester, Widget screen) async {
  await tester.pumpWidget(
    MaterialApp(
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(disableAnimations: true),
        child: child!,
      ),
      home: screen,
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> pull(WidgetTester tester) async {
  await tester.drag(
    find.byType(SingleChildScrollView).first,
    const Offset(0, 400),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
  await tester.pump();
}

void main() {
  GoogleFonts.config.allowRuntimeFetching = false;
  testWidgets('profile pull keeps cached details, applies updates and survives failure', (tester) async {
    var reads = 0;
    Completer<PharmProfile>? held;
    await start(tester, P07Profile(load: () async {
      reads++;
      return held == null
          ? const PharmProfile(fullName: 'Original pharmacist', licenceNumber: 'TEST')
          : held.future;
    }));
    held = Completer<PharmProfile>();
    await pull(tester);
    expect(reads, 2);
    expect(find.text('Original pharmacist'), findsOneWidget);
    expect(find.byType(RefreshProgressIndicator), findsOneWidget);
    held.complete(const PharmProfile(fullName: 'Updated pharmacist', licenceNumber: 'TEST'));
    await tester.pumpAndSettle();
    expect(find.text('Updated pharmacist'), findsOneWidget);
    expect(find.byType(RefreshProgressIndicator), findsNothing);
    held = Completer<PharmProfile>();
    await pull(tester);
    held.completeError(StateError('offline'));
    await tester.pumpAndSettle();
    expect(find.text('Updated pharmacist'), findsOneWidget);
    expect(find.byType(RefreshProgressIndicator), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets(
    'a downward swipe started mid-scroll can reach the top and refresh',
    (tester) async {
      var reads = 0;
      await start(
        tester,
        PScreen(
          onRefresh: () async {
            reads++;
          },
          body: Column(children: [for (var i = 0; i < 80; i++) Text('Row $i')]),
        ),
      );
      tester
          .state<ScrollableState>(find.byType(Scrollable))
          .position
          .jumpTo(150);
      await tester.pump();
      await tester.drag(
        find.byType(SingleChildScrollView),
        const Offset(0, 700),
      );
      await tester.pumpAndSettle();
      expect(reads, 1);
      await tester.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'header, footer and bottom-bar swipes refresh while taps still work',
    (tester) async {
      var reads = 0, taps = 0;
      Widget fixed(String name) => SizedBox(
        key: ValueKey(name),
        width: double.infinity,
        height: 65,
        child: TextButton(onPressed: () => taps++, child: Text(name)),
      );
      await start(
        tester,
        PScreen(
          top: fixed('header'),
          footer: fixed('footer'),
          bottom: fixed('bottom'),
          onRefresh: () async {
            reads++;
          },
          body: const Text('Page content'),
        ),
      );
      for (final name in ['header', 'footer', 'bottom']) {
        final target = find.byKey(ValueKey(name));
        await tester.tap(target);
        await tester.pumpAndSettle();
        final before = reads, tapsBefore = taps;
        await tester.drag(target, const Offset(0, 240));
        await tester.pumpAndSettle();
        expect(reads, before + 1, reason: '$name swipe refreshes');
        expect(taps, tapsBefore, reason: 'drag must not activate the button');
      }
      expect(taps, 3);
      await tester.pumpWidget(const SizedBox());
    },
  );
  testWidgets('blank space across the entire viewport accepts pull gestures', (
    tester,
  ) async {
    var reads = 0;
    await start(
      tester,
      PScreen(
        top: const SizedBox(height: 70),
        bottom: const SizedBox(height: 50),
        onRefresh: () async {
          reads++;
        },
        body: const Text('Short content'),
      ),
    );
    final viewport = tester.getRect(find.byType(SingleChildScrollView));
    expect(viewport.height, greaterThan(300));
    for (final start in [
      Offset(viewport.left + 15, viewport.center.dy),
      Offset(viewport.right - 15, viewport.center.dy),
      Offset(viewport.center.dx, viewport.bottom - 30),
    ]) {
      final before = reads;
      await tester.dragFrom(start, const Offset(0, 400));
      await tester.pumpAndSettle();
      expect(reads, before + 1);
    }
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets(
    'short page pull animates, waits for the read, and ignores repeated pulls',
    (tester) async {
      final held = Completer<void>();
      var reads = 0;
      await start(
        tester,
        PScreen(
          onRefresh: () {
            reads++;
            return held.future;
          },
          body: const Text('Cached content'),
        ),
      );
      await pull(tester);
      expect(reads, 1);
      expect(find.byType(RefreshProgressIndicator), findsOneWidget);
      expect(find.text('Cached content'), findsOneWidget);
      await pull(tester);
      expect(reads, 1);
      held.complete();
      await tester.pumpAndSettle();
      expect(find.byType(RefreshProgressIndicator), findsNothing);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('queue pull fetches current pending count', (tester) async {
    final repo = q.FakeQueue();
    await start(tester, P17CallQueue(repository: repo));
    expect(find.text('Yêu cầu tư vấn nhắn tin (1)'), findsOneWidget);
    repo.records = [];
    await pull(tester);
    await tester.pumpAndSettle();
    expect(repo.reads, 2);
    expect(find.text('Yêu cầu tư vấn nhắn tin (0)'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('duty pull refreshes profile and pending information', (
    tester,
  ) async {
    var reads = 0, pending = 1;
    await start(
      tester,
      P11DutyConsole(
        load: () async {
          reads++;
          return const PharmProfile(
            fullName: 'Test',
            licenceNumber: 'TEST',
            onDuty: true,
          );
        },
        loadNumbers: () async => const DutyNumbers([], null),
        loadPending: () async => (pending, false),
        loadCompleted: () async => [],
        loadRequestedBookings: () async => 0,
        loadPeriods: () async => [],
      ),
    );
    pending = 2;
    await pull(tester);
    await tester.pumpAndSettle();
    expect(reads, 2);
    expect(
      find.text('XEM YÊU CẦU TƯ VẤN NHẮN TIN · 2 ĐANG CHỜ...'),
      findsOneWidget,
    );
    pending = 0;
    await pull(tester);
    await tester.pumpAndSettle();
    expect(find.textContaining('XEM YÊU CẦU TƯ VẤN NHẮN TIN'), findsNothing);
    pending = 1;
    await pull(tester);
    await tester.pumpAndSettle();
    expect(
      find.text('XEM YÊU CẦU TƯ VẤN NHẮN TIN · 1 ĐANG CHỜ...'),
      findsOneWidget,
    );
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('appointments pull refreshes current list', (tester) async {
    final repo = b.FakeBookings();
    await start(tester, P46Appointments(repository: repo));
    repo.items = [];
    await pull(tester);
    await tester.pumpAndSettle();
    expect(repo.lists.length, 2);
    expect(find.byKey(const ValueKey('booking-${b.bookingId}')), findsNothing);
    expect(find.text('Không có yêu cầu nào đang chờ duyệt.'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('earnings pull refreshes snapshot without leaving the page', (
    tester,
  ) async {
    final month = DateTime(2026, 10);
    var earnings = <Earning>[];
    var fail = false;
    var reads = 0;
    await start(
      tester,
      P29Earnings(
        load: () async {
          reads++;
          if (fail) throw StateError('offline earnings refresh');
          return (
            earnings: earnings,
            payouts: <Payout>[],
            rate: 0.3,
            bankLast4: '6789',
          );
        },
      ),
    );
    earnings = [Earning(id: 's1', kind: 'CONSULTATION', amountVnd: 30000, earnedMonth: month, createdAt: month)];
    await pull(tester);
    await tester.pumpAndSettle();
    expect(reads, 2);
    expect(find.textContaining('30.000', findRichText: true), findsWidgets);
    fail = true;
    await pull(tester);
    await tester.pumpAndSettle();
    expect(reads, 3);
    expect(find.textContaining('30.000', findRichText: true), findsWidgets);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });
}
