import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/booking_api.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/consultation_models.dart';
import 'package:drfamilyoi_mobile_pharmacist/pharmacist/screens/bookings.dart';
import 'booking_test.dart' as b;

class BoundaryBookings extends b.FakeBookings {
  DateTime now = b
      .booking(BookingStatus.confirmed)
      .startsAt
      .subtract(const Duration(minutes: 5, seconds: 1));
  ConsultationFailure? readFailure;
  Completer<(Booking, DateTime)>? held;
  BoundaryBookings() {
    current = b.booking(BookingStatus.confirmed);
  }
  @override
  Future<(Booking, DateTime)> detail(String id) async {
    details++;
    if (readFailure != null) throw readFailure!;
    return held == null ? (current, now) : held!.future;
  }

  void open() {
    current = b.booking(BookingStatus.confirmed, canJoin: true);
    now = current.startsAt.subtract(const Duration(minutes: 4, seconds: 59));
  }
}

class RacingBookings extends BoundaryBookings {
  final oldRead = Completer<(Booking, DateTime)>();
  @override
  Future<(Booking, DateTime)> detail(String id) async {
    details++;
    if (details == 2) return oldRead.future;
    return (current, now);
  }
}

Future<GlobalKey<NavigatorState>> start(
  WidgetTester t,
  BoundaryBookings repo, {
  String? Function()? account,
}) async {
  final navigator = GlobalKey<NavigatorState>();
  await t.pumpWidget(
    MaterialApp(
      navigatorKey: navigator,
      initialRoute: 'p47',
      onGenerateRoute: (s) => MaterialPageRoute(
        settings: RouteSettings(name: s.name, arguments: b.bookingId),
        builder: (_) => P47BookingRequest(repository: repo, accountId: account),
      ),
    ),
  );
  if (repo.held == null) {
    await t.pumpAndSettle();
  } else {
    await t.pump(const Duration(milliseconds: 350));
  }
  return navigator;
}

void main() {
  GoogleFonts.config.allowRuntimeFetching = false;
  testWidgets('cancelled pharmacist booking retains its cancellation reason', (t) async {
    final repo = BoundaryBookings()
      ..current = b.booking(BookingStatus.cancelled, reason: 'Gói Gold đã kết thúc');
    await start(t, repo);
    expect(find.text('Lý do huỷ: Gói Gold đã kết thúc'), findsOneWidget);
    expect(repo.joins, isEmpty);
    await t.pumpWidget(const SizedBox());
  });
  testWidgets('pharmacist detail enables join at boundary without reopening', (
    t,
  ) async {
    final repo = BoundaryBookings();
    await start(t, repo);
    expect(find.text('Vào phiên'), findsNothing);
    expect(repo.details, 1);
    repo.open();
    await t.pump(const Duration(seconds: 1));
    await t.pumpAndSettle();
    expect(repo.details, 2);
    expect(find.text('Vào phiên'), findsOneWidget);
    expect(find.text('Phòng tư vấn mở 5 phút trước giờ hẹn.'), findsNothing);
    await t.pumpWidget(const SizedBox());
  });
  testWidgets(
    'failed boundary read retains detail then automatically recovers',
    (t) async {
      final repo = BoundaryBookings();
      await start(t, repo);
      repo.readFailure = const ConsultationFailure(503, 0);
      await t.pump(const Duration(seconds: 1));
      await t.pumpAndSettle();
      expect(repo.details, 2);
      expect(find.text('Nguyễn Thị Lan'), findsOneWidget);
      expect(find.text('THỬ LẠI'), findsOneWidget);
      repo.readFailure = null;
      repo.open();
      await t.pump(const Duration(seconds: 2));
      await t.pumpAndSettle();
      expect(repo.details, 3);
      expect(find.text('Vào phiên'), findsOneWidget);
      expect(find.text('THỬ LẠI'), findsNothing);
      await t.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'covered detail pauses boundary reads and refreshes when revealed',
    (t) async {
      final repo = BoundaryBookings();
      final navigator = await start(t, repo);
      unawaited(
        navigator.currentState!.push(
          MaterialPageRoute(
            builder: (_) => const Scaffold(body: Text('Covered')),
          ),
        ),
      );
      await t.pumpAndSettle();
      repo.open();
      await t.pump(const Duration(seconds: 2));
      expect(repo.details, 1);
      navigator.currentState!.pop();
      await t.pumpAndSettle();
      expect(repo.details, 2);
      expect(find.text('Vào phiên'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
    },
  );
  testWidgets('background pauses reads; resume refreshes current permission', (
    t,
  ) async {
    final repo = BoundaryBookings();
    await start(t, repo);
    for (final state in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
    ]) {
      t.binding.handleAppLifecycleStateChanged(state);
    }
    repo.open();
    await t.pump(const Duration(seconds: 2));
    expect(repo.details, 1);
    for (final state in [
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      t.binding.handleAppLifecycleStateChanged(state);
    }
    await t.pumpAndSettle();
    expect(repo.details, 2);
    expect(find.text('Vào phiên'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });
  testWidgets('pre-accept refresh cannot overwrite the accepted appointment', (
    t,
  ) async {
    final repo = RacingBookings()..current = b.booking(BookingStatus.requested);
    await start(t, repo);
    final oldBooking = repo.current;
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await t.pump();
    expect(repo.details, 2);
    await t.tap(find.text('Xác nhận'));
    await t.pumpAndSettle();
    expect(repo.accepts, 1);
    expect(repo.details, 3);
    expect(find.text('Xác nhận'), findsNothing);
    repo.oldRead.complete((oldBooking, repo.now));
    await t.pumpAndSettle();
    expect(find.text('Xác nhận'), findsNothing);
    expect(find.text('ĐÃ XÁC NHẬN'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });
  testWidgets('late previous-account detail is discarded', (t) async {
    final repo = BoundaryBookings()..held = Completer<(Booking, DateTime)>();
    var account = 'old-account';
    await start(t, repo, account: () => account);
    account = 'new-account';
    repo.held!.complete((repo.current, repo.now));
    await t.pumpAndSettle();
    expect(find.text('Nguyễn Thị Lan'), findsNothing);
    expect(find.textContaining('Phiên đăng nhập đã thay đổi'), findsOneWidget);
    await t.pump(const Duration(seconds: 3));
    expect(repo.details, 1);
    await t.pumpWidget(const SizedBox());
  });
}
