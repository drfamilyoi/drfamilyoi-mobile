import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/consultation_controller.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/consultation_eligibility.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/consultation_models.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/consultation_runtime.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/consultation_routing.dart';
import 'package:drfamilyoi_mobile_pharmacist/screens/consultation/consultation_views.dart';
import 'package:drfamilyoi_mobile_pharmacist/screens/consultation/booking_views.dart'
    show BookingPharmacist;
import 'consultation_test.dart' as f;
import 'dfoi_297_test.dart' as hub;
import 'hub_fakes.dart';
import 'package:drfamilyoi_mobile_pharmacist/prototype/app.dart' as production;

const other = '55555555-5555-5555-5555-555555555555';
const newId = '66666666-6666-6666-6666-666666666666';
ConsultationDetail state(
  ConsultationStatus status, {
  int seconds = 900,
  String id = f.session,
  String patient = f.patient,
  String pharmacist = f.pharmacist,
}) => ConsultationDetail(
  ConsultationSession(
    id: id,
    patientId: patient,
    pharmacistId: pharmacist,
    patientName: 'Người thử',
    pharmacistName: 'DS. Nguyễn Hoàng Minh Phương',
    topic: 'Tôi muốn hỏi về tương tác thuốc và cách dùng thuốc đúng giờ',
    requestNote:
        'Tôi đang dùng thuốc theo đơn. Xin tư vấn cách dùng và những điều cần lưu ý khi uống cùng bữa ăn.',
    status: status,
    createdAt: f.now,
    expiresAt: f.now.add(Duration(seconds: seconds)),
  ),
  f.now,
);

class Repo extends hub.HubRepository {
  bool duty = true;
  Completer<ConsultationDetail>? cancelHeld;
  @override
  Future<ConsultationPage<ConsultationPharmacist>> directory({
    String? afterId,
  }) async {
    final page = await super.directory(afterId: afterId);
    return ConsultationPage(
      [
        ...page.items,
        ConsultationPharmacist(
          id: other,
          name: 'DS. Trần Thị Minh Anh',
          specialties: const ['Dược lâm sàng'],
          rating: 0,
          ratingCount: 0,
          onDuty: duty,
        ),
      ],
      null,
      f.now,
    );
  }

  @override
  Future<ConsultationDetail> detail(String id) async {
    if (id == newId) {
      reads++;
      return state(ConsultationStatus.pending, id: newId, pharmacist: other);
    }
    return super.detail(id);
  }

  @override
  Future<ConsultationDetail> create(
    String id,
    String topic,
    String? note,
  ) async {
    payloads.add((id, topic, note));
    creates++;
    if (createFailure != null) throw createFailure!;
    if (holdCreate != null) return holdCreate!.future;
    return state(ConsultationStatus.pending, id: newId, pharmacist: id);
  }

  @override
  Future<ConsultationDetail> cancel(String id) async {
    if (cancelHeld != null) {
      cancels++;
      return cancelHeld!.future;
    }
    return super.cancel(id);
  }
}

Future<void> tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Widget app(
  Widget child, {
  GlobalKey<NavigatorState>? nav,
  double scale = 1,
  GlobalKey? capture,
  void Function(RouteSettings)? routing,
}) => MaterialApp(
  theme: ThemeData(
    textTheme: GoogleFonts.sourceSerif4TextTheme(),
    colorScheme: ColorScheme.fromSeed(
      seedColor: const Color(0xff1a391a),
      primary: const Color(0xff1a391a),
      surface: const Color(0xfff3f2f2),
    ),
  ),
  navigatorKey: nav,
  navigatorObservers: [consultationRouteObserver],
  builder: (context, body) => MediaQuery(
    data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
    child: RepaintBoundary(key: capture, child: body!),
  ),
  onGenerateRoute: (settings) {
    routing?.call(settings);
    return MaterialPageRoute<void>(
      settings: settings,
      builder: (_) => Scaffold(body: Text('route ${settings.name}')),
    );
  },
  home: child,
);
Future<void> waiting(
  WidgetTester tester,
  Repo repo, {
  HubEligibility? eligibility,
  Duration Function()? elapsed,
  GlobalKey<NavigatorState>? nav,
  Future<bool> Function(dynamic)? chat,
  ConsultationRecoveryOwner? owner,
  void Function(RouteSettings)? routing,
}) async {
  await tester.pumpWidget(
    app(
      ConsultationRequestView(
        sessionId: f.session,
        repository: repo,
        eligibility: eligibility ?? HubEligibility(),
        elapsedNow: elapsed,
        recoveryOwner: owner,
        onChat: chat,
      ),
      nav: nav,
      routing: routing,
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> select(WidgetTester tester) async {
  await tap(tester, find.text('Chọn dược sĩ khác').last);
}

Future<void> sheet(WidgetTester tester) =>
    tap(tester, find.byKey(const ValueKey('recover-$other')));
void main() {
  GoogleFonts.config.allowRuntimeFetching = false;
  test(
    'detail anchor advances monotonically and reanchors only successful reads',
    () async {
      final r = Repo()..value = state(ConsultationStatus.pending, seconds: 80);
      var elapsed = Duration.zero;
      final c = ConsultationController(
        r,
        sessionId: f.session,
        elapsedNow: () => elapsed,
      );
      await c.refresh();
      elapsed = const Duration(seconds: 17);
      expect(c.serverTimeFor(f.session), f.now.add(elapsed));
      r.value = ConsultationDetail(
        r.value.session,
        f.now.add(const Duration(seconds: 30)),
      );
      await c.refresh();
      elapsed += const Duration(seconds: 2);
      expect(
        c.serverTimeFor(f.session),
        f.now.add(const Duration(seconds: 32)),
      );
      r.failure = const ConsultationFailure(0, 0);
      await c.refresh();
      elapsed += const Duration(seconds: 2);
      expect(
        c.serverTimeFor(f.session),
        f.now.add(const Duration(seconds: 34)),
      );
      c.dispose();
    },
  );
  testWidgets('one-second ticks, bounded zero reads and authoritative PENDING', (
    tester,
  ) async {
    final r = Repo()..value = state(ConsultationStatus.pending, seconds: 3);
    var elapsed = Duration.zero;
    await waiting(tester, r, elapsed: () => elapsed);
    expect(find.text('00:03'), findsOneWidget);
    for (var i = 1; i <= 4; i++) {
      elapsed = Duration(seconds: i);
      r.value = ConsultationDetail(r.value.session, f.now.add(elapsed));
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();
    }
    expect(find.text('00:00'), findsOneWidget);
    expect(find.text('Đang cập nhật trạng thái…'), findsOneWidget);
    expect(find.text('Yêu cầu đã hết hạn'), findsNothing);
    expect(r.reads, 2);
    // Further zero ticks add no reads; the existing five-second fallback remains.
    elapsed = const Duration(seconds: 5);
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    expect(r.reads, 2);
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets('hidden and background timers stop, reveal/resume reanchors', (
    tester,
  ) async {
    final r = Repo()..value = state(ConsultationStatus.pending, seconds: 90);
    final nav = GlobalKey<NavigatorState>();
    var elapsed = Duration.zero;
    await waiting(tester, r, nav: nav, elapsed: () => elapsed);
    nav.currentState!.push(
      MaterialPageRoute<void>(
        builder: (_) => const Scaffold(body: Text('cover')),
      ),
    );
    await tester.pumpAndSettle();
    final reads = r.reads;
    elapsed = const Duration(seconds: 20);
    await tester.pump(const Duration(seconds: 20));
    expect(r.reads, reads);
    r.value = ConsultationDetail(
      r.value.session,
      f.now.add(const Duration(seconds: 20)),
    );
    nav.currentState!.pop();
    await tester.pumpAndSettle();
    expect(find.text('01:10'), findsOneWidget);
    expect(r.reads, reads + 1);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump(const Duration(seconds: 20));
    expect(r.reads, reads + 1);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(r.reads, reads + 2);
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets('back leaves without cancellation', (tester) async {
    final r = Repo();
    final nav = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      app(const Scaffold(body: Text('origin')), nav: nav),
    );
    nav.currentState!.push(
      MaterialPageRoute<void>(
        builder: (_) =>
            ConsultationRequestView(sessionId: f.session, repository: r),
      ),
    );
    await tester.pumpAndSettle();
    nav.currentState!.pop();
    await tester.pumpAndSettle();
    expect(r.cancels, 0);
    expect(find.text('origin'), findsOneWidget);
  });
  testWidgets(
    'cancel dismiss and duplicate taps never cancel until confirmed',
    (tester) async {
      final r = Repo();
      await waiting(tester, r);
      await tap(tester, find.text('Hủy yêu cầu'));
      expect(r.cancels, 0);
      expect(find.byType(AlertDialog), findsOneWidget);
      await tap(tester, find.text('Tiếp tục chờ'));
      expect(r.cancels, 0);
      await tap(tester, find.text('Hủy yêu cầu'));
      await tap(tester, find.byKey(const ValueKey('confirm-cancel')));
      expect(r.cancels, 1);
      expect(find.text('Yêu cầu đã hủy'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    },
  );
  for (final race in [
    ConsultationStatus.active,
    ConsultationStatus.expired,
    ConsultationStatus.rejected,
  ]) {
    testWidgets('confirmation rechecks server race $race', (tester) async {
      final r = Repo();
      var opens = 0;
      await waiting(
        tester,
        r,
        chat: (_) async {
          opens++;
          return true;
        },
      );
      await tap(tester, find.text('Hủy yêu cầu'));
      r.value = state(race);
      await tap(tester, find.byKey(const ValueKey('confirm-cancel')));
      expect(r.cancels, 0);
      expect(opens, race == ConsultationStatus.active ? 1 : 0);
      await tester.pumpWidget(const SizedBox());
    });
  }
  for (final failure in [
    const ConsultationFailure(0, 0, uncertain: true),
    const ConsultationFailure(409, 4006),
  ]) {
    testWidgets(
      'cancel refusal/timeout retains actual state ${failure.status}',
      (tester) async {
        final r = Repo()..cancelFailure = failure;
        await waiting(tester, r);
        await tap(tester, find.text('Hủy yêu cầu'));
        await tap(tester, find.byKey(const ValueKey('confirm-cancel')));
        expect(r.cancels, 1);
        expect(find.text('Yêu cầu đã hủy'), findsNothing);
        expect(find.text('Đang chờ dược sĩ'), findsOneWidget);
        expect(find.text('Thử lại'), findsOneWidget);
        await tester.pumpWidget(const SizedBox());
      },
    );
  }
  testWidgets('single-flight cancellation while server response held', (
    tester,
  ) async {
    final r = Repo()..cancelHeld = Completer<ConsultationDetail>();
    await waiting(tester, r);
    await tap(tester, find.text('Hủy yêu cầu'));
    await tap(tester, find.byKey(const ValueKey('confirm-cancel')));
    expect(r.cancels, 1);
    await tap(tester, find.text('Đang hủy…'));
    expect(r.cancels, 1);
    r.value = state(ConsultationStatus.active);
    r.cancelHeld!.complete(r.value);
    await tester.pumpAndSettle();
    expect(find.text('Yêu cầu đã hủy'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets(
    'account switch in dialog invalidates cancellation and private content',
    (tester) async {
      final r = Repo();
      await waiting(tester, r);
      await tap(tester, find.text('Hủy yêu cầu'));
      r.accountId = other;
      await tap(tester, find.byKey(const ValueKey('confirm-cancel')));
      expect(r.cancels, 0);
      expect(find.text(r.value.session.topic), findsNothing);
      await tester.pumpWidget(const SizedBox());
    },
  );
  for (final status in [
    ConsultationStatus.rejected,
    ConsultationStatus.expired,
    ConsultationStatus.cancelled,
  ]) {
    testWidgets(
      'distinct $status outcome and original pharmacist booking contract',
      (tester) async {
        final r = Repo()..value = state(status);
        RouteSettings? route;
        await waiting(tester, r, routing: (value) => route = value);
        final expected = switch (status) {
          ConsultationStatus.rejected => 'Dược sĩ đã từ chối yêu cầu này',
          ConsultationStatus.expired => 'Đã hết thời gian chờ phản hồi',
          _ => 'Bạn đã hủy yêu cầu tư vấn',
        };
        expect(find.text(expected), findsOneWidget);
        expect(find.textContaining('CONS_'), findsNothing);
        await tap(
          tester,
          find.text('Đặt lịch với ${r.value.session.pharmacistName}'),
        );
        expect(route!.name, 's55');
        final p = route!.arguments as BookingPharmacist;
        expect(p.id, f.pharmacist);
        expect(p.name, r.value.session.pharmacistName);
        expect(r.creates, 0);
        await tester.pumpWidget(const SizedBox());
      },
    );
  }
  testWidgets(
    'cold String-ID recovery retains raw edits across selection dismissal and refresh',
    (tester) async {
      final r = Repo()..value = state(ConsultationStatus.expired);
      final nav = GlobalKey<NavigatorState>();
      await waiting(tester, r, nav: nav);
      await select(tester);
      expect(
        find.byKey(const ValueKey('recover-${f.pharmacist}')),
        findsNothing,
      );
      await sheet(tester);
      expect(r.creates, 0);
      expect(
        tester
            .widget<TextField>(find.byKey(const ValueKey('consultation-topic')))
            .controller!
            .text,
        r.value.session.topic,
      );
      await tester.enterText(
        find.byKey(const ValueKey('consultation-topic')),
        '  Nội dung đã sửa  ',
      );
      await tester.enterText(
        find.byKey(const ValueKey('consultation-note')),
        ' Ghi chú mới ',
      );
      await tap(tester, find.text('Đóng'));
      nav.currentState!.pop();
      await tester.pumpAndSettle();
      await select(tester);
      await sheet(tester);
      expect(
        tester
            .widget<TextField>(find.byKey(const ValueKey('consultation-topic')))
            .controller!
            .text,
        '  Nội dung đã sửa  ',
      );
      expect(
        tester
            .widget<TextField>(find.byKey(const ValueKey('consultation-note')))
            .controller!
            .text,
        ' Ghi chú mới ',
      );
      expect(r.creates, 0);
      await tester.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'explicit sheet submit opens only server-returned NEW session ID',
    (tester) async {
      final r = Repo()..value = state(ConsultationStatus.rejected);
      await waiting(tester, r);
      await select(tester);
      await sheet(tester);
      expect(r.creates, 0);
      await tap(tester, find.text('Gửi yêu cầu'));
      final view = tester.widget<ConsultationRequestView>(
        find.byType(ConsultationRequestView).last,
      );
      expect(view.sessionId, newId);
      expect(r.creates, 1);
      expect(r.payloads.single.$1, other);
      expect(r.payloads.single.$2, r.value.session.topic);
      await tester.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'uncertain create persists through sheet and selection route changes',
    (tester) async {
      final r = Repo()
        ..value = state(ConsultationStatus.cancelled)
        ..createFailure = const ConsultationFailure(0, 0, uncertain: true);
      final nav = GlobalKey<NavigatorState>();
      await waiting(tester, r, nav: nav);
      await select(tester);
      await sheet(tester);
      await tap(tester, find.text('Gửi yêu cầu'));
      expect(r.creates, 1);
      await tap(tester, find.text('Đóng'));
      nav.currentState!.pop();
      await tester.pumpAndSettle();
      await select(tester);
      await tap(tester, find.byKey(const ValueKey('recover-$other')));
      expect(find.byType(TextField), findsNothing);
      expect(r.creates, 1);
      await tap(tester, find.text('Tải lại danh sách'));
      expect(r.creates, 1);
      await tester.pumpWidget(const SizedBox());
    },
  );
  for (final covered in ['OWN', 'FAMILY', 'false', 'unknown']) {
    testWidgets('fresh recovery eligibility $covered', (tester) async {
      final r = Repo()..value = state(ConsultationStatus.expired);
      final e = HubEligibility()
        ..value = switch (covered) {
          'false' => const ConsultationCoverage.uncovered(),
          'unknown' => const ConsultationCoverage.unavailable(),
          _ => ConsultationCoverage.covered(
            covered,
            'GOLD',
            DateTime.utc(2027),
          ),
        };
      RouteSettings? route;
      await waiting(
        tester,
        r,
        eligibility: e,
        routing: (value) => route = value,
      );
      expect(e.reads, 0);
      await select(tester);
      if (covered == 'false') {
        expect(route!.name, 's39');
      } else if (covered == 'unknown') {
        expect(find.text('Thử lại quyền tư vấn'), findsOneWidget);
        expect(find.byType(TextField), findsNothing);
      } else {
        await sheet(tester);
        expect(find.byType(TextField), findsNWidgets(2));
        expect(e.reads, 2);
      }
      expect(r.creates, 0);
      await tester.pumpWidget(const SizedBox());
    });
  }
  testWidgets('selection rechecks changed duty before opening sheet', (
    tester,
  ) async {
    final r = Repo()..value = state(ConsultationStatus.rejected);
    await waiting(tester, r);
    await select(tester);
    r.duty = false;
    await tap(tester, find.byKey(const ValueKey('recover-$other')));
    expect(find.byType(TextField), findsNothing);
    expect(r.creates, 0);
    expect(
      find.text('Dược sĩ không còn khả dụng. Vui lòng chọn lại.'),
      findsOneWidget,
    );
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets('hub waiting reuses its exact directory controller owner', (
    tester,
  ) async {
    final r = Repo()
      ..own = [hub.session(f.session, ConsultationStatus.pending)];
    await tester.pumpWidget(
      app(
        S31ConsultationDirectory(
          repository: r,
          eligibility: HubEligibility(),
          bookings: HubBookings(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tap(tester, find.text('Xem yêu cầu'));
    final w = tester.widget<ConsultationRequestView>(
      find.byType(ConsultationRequestView),
    );
    final owner = w.recoveryOwner!;
    expect(owner.ownsController, false);
    owner.controller.uncertainCreate = true;
    r.value = state(ConsultationStatus.expired);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    await select(tester);
    expect(owner.controller.uncertainCreate, true);
    expect(r.creates, 0);
    await tester.pumpWidget(const SizedBox());
  });
  for (final throws in [false, true]) {
    testWidgets(
      'auto-chat failure $throws retains manual retry and deduplicates success',
      (tester) async {
        final r = Repo()..value = state(ConsultationStatus.active);
        var opens = 0;
        await waiting(
          tester,
          r,
          chat: (_) async {
            opens++;
            if (opens == 1) {
              if (throws) throw StateError('failed');
              return false;
            }
            return true;
          },
        );
        expect(opens, 1);
        expect(find.textContaining('Chưa mở được'), findsOneWidget);
        await tap(tester, find.text('Mở cuộc tư vấn'));
        expect(opens, 2);
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        await tester.pumpAndSettle();
        expect(opens, 2);
        await tester.pumpWidget(const SizedBox());
      },
    );
  }
  testWidgets(
    'completed detail opens typed read-only destination only on explicit action',
    (tester) async {
      final r = Repo()..value = state(ConsultationStatus.completed);
      var opens = 0;
      await waiting(
        tester,
        r,
        chat: (d) async {
          expect(d.detail.session.status, ConsultationStatus.completed);
          opens++;
          return true;
        },
      );
      expect(opens, 0);
      await tap(tester, find.text('Mở cuộc tư vấn'));
      expect(opens, 1);
      await tester.pumpWidget(const SizedBox());
    },
  );
  testWidgets('late foreign account detail never opens chat', (tester) async {
    final r = Repo()..held = Completer<ConsultationDetail>();
    var opens = 0;
    await tester.pumpWidget(
      app(
        ConsultationRequestView(
          sessionId: f.session,
          repository: r,
          onChat: (_) async {
            opens++;
            return true;
          },
        ),
      ),
    );
    await tester.pump();
    r.accountId = other;
    r.held!.complete(state(ConsultationStatus.active));
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(opens, 0);
    expect(find.text(r.value.session.topic), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });
  test(
    'account stream permanently invalidates an owner across same-ID relogin',
    () async {
      final r = Repo();
      final accounts = StreamController<String?>.broadcast(sync: true);
      final c = ConsultationController(r, accounts: accounts.stream);
      final owner = ConsultationRecoveryOwner(c)..retain();
      owner.seed(state(ConsultationStatus.expired).session);
      c.uncertainCreate = true;
      accounts.add(null);
      accounts.add(f.patient);
      expect(owner.valid, false);
      expect(c.uncertainCreate, true);
      expect(await c.submit('topic', 'note'), isNull);
      expect(r.creates, 0);
      owner.release();
      c.dispose();
      await accounts.close();
    },
  );
  testWidgets('system back dismisses cancel dialog without cancellation', (
    tester,
  ) async {
    final r = Repo();
    final nav = GlobalKey<NavigatorState>();
    await waiting(tester, r, nav: nav);
    await tap(tester, find.text('Hủy yêu cầu'));
    nav.currentState!.pop();
    await tester.pumpAndSettle();
    expect(r.cancels, 0);
    expect(find.byType(AlertDialog), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets(
    'failed confirmation read keeps last-known pending and does not cancel',
    (tester) async {
      final r = Repo();
      await waiting(tester, r);
      await tap(tester, find.text('Hủy yêu cầu'));
      r.failure = const ConsultationFailure(503, 0);
      await tap(tester, find.byKey(const ValueKey('confirm-cancel')));
      expect(r.cancels, 0);
      expect(find.text('Đang chờ dược sĩ'), findsOneWidget);
      expect(
        find.text('Đang hiển thị thông tin đã tải trước đó.'),
        findsOneWidget,
      );
      r.failure = null;
      await tap(tester, find.text('Thử lại'));
      expect(
        find.text('Đang hiển thị thông tin đã tải trước đó.'),
        findsNothing,
      );
      await tester.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'confirmation read serializes another cancel tap; disposal never writes',
    (tester) async {
      final r = Repo();
      await waiting(tester, r);
      await tap(tester, find.text('Hủy yêu cầu'));
      r.held = Completer<ConsultationDetail>();
      await tap(tester, find.byKey(const ValueKey('confirm-cancel')));
      await tap(tester, find.text('Hủy yêu cầu'));
      expect(find.byType(AlertDialog), findsNothing);
      expect(r.cancels, 0);
      await tester.pumpWidget(const SizedBox());
      r.held!.complete(state(ConsultationStatus.pending));
      await tester.pumpAndSettle();
      expect(r.cancels, 0);
    },
  );
  testWidgets(
    'coverage changes after directory selection block sheet with fresh read',
    (tester) async {
      final r = Repo()..value = state(ConsultationStatus.rejected);
      final e = HubEligibility();
      RouteSettings? route;
      await waiting(tester, r, eligibility: e, routing: (s) => route = s);
      await select(tester);
      e.value = const ConsultationCoverage.uncovered();
      await sheet(tester);
      expect(route!.name, 's39');
      expect(find.byType(TextField), findsNothing);
      expect(r.creates, 0);
      await tester.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'unknown recovery retries successfully and never creates on refresh',
    (tester) async {
      final r = Repo()..value = state(ConsultationStatus.rejected);
      final e = HubEligibility()
        ..value = const ConsultationCoverage.unavailable();
      await waiting(tester, r, eligibility: e);
      await select(tester);
      e.value = ConsultationCoverage.covered(
        'FAMILY',
        'GOLD',
        DateTime.utc(2027),
      );
      await tap(tester, find.text('Thử lại quyền tư vấn'));
      await sheet(tester);
      expect(find.byType(TextField), findsNWidgets(2));
      expect(r.creates, 0);
      await tester.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'server duty refusal retains later raw edits across a reopened sheet',
    (tester) async {
      final r = Repo()
        ..value = state(ConsultationStatus.expired)
        ..createFailure = const ConsultationFailure(409, 4004);
      await waiting(tester, r);
      await select(tester);
      await sheet(tester);
      await tester.enterText(
        find.byKey(const ValueKey('consultation-topic')),
        '  Chủ đề khác  ',
      );
      await tester.enterText(
        find.byKey(const ValueKey('consultation-note')),
        '  Ghi chú khác  ',
      );
      await tap(tester, find.text('Gửi yêu cầu'));
      expect(r.payloads.single, (other, '  Chủ đề khác  ', '  Ghi chú khác  '));
      expect(
        find.byType(ConsultationRequestView),
        findsNothing,
      ); // Waiting is below the selector/sheet.
      await tap(tester, find.text('Đóng'));
      await sheet(tester);
      expect(
        tester
            .widget<TextField>(find.byKey(const ValueKey('consultation-topic')))
            .controller!
            .text,
        '  Chủ đề khác  ',
      );
      expect(r.creates, 1);
      await tester.pumpWidget(const SizedBox());
    },
  );
  testWidgets('late recovery coverage/account switch opens no sheet or POST', (
    tester,
  ) async {
    final r = Repo()..value = state(ConsultationStatus.expired);
    final e = HubEligibility();
    await waiting(tester, r, eligibility: e);
    await select(tester);
    e.held = Completer<ConsultationCoverage>();
    await tester.tap(find.byKey(const ValueKey('recover-$other')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.byKey(const ValueKey('request-sheet-loading')), findsOneWidget);
    r.accountId = other;
    e.held!.complete(
      ConsultationCoverage.covered('OWN', 'GOLD', DateTime.utc(2027)),
    );
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsNothing);
    expect(r.creates, 0);
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets('hidden late ACTIVE waits for fresh reveal read before opening', (
    tester,
  ) async {
    final r = Repo()..held = Completer<ConsultationDetail>();
    final nav = GlobalKey<NavigatorState>();
    var opens = 0;
    await tester.pumpWidget(
      app(
        ConsultationRequestView(
          sessionId: f.session,
          repository: r,
          onChat: (_) async {
            opens++;
            return true;
          },
        ),
        nav: nav,
      ),
    );
    await tester.pump();
    nav.currentState!.push(
      MaterialPageRoute<void>(
        builder: (_) => const Scaffold(body: Text('cover')),
      ),
    );
    r.held!.complete(state(ConsultationStatus.active));
    await tester.pumpAndSettle();
    expect(opens, 0);
    r.held = null;
    r.value = state(ConsultationStatus.completed);
    nav.currentState!.pop();
    await tester.pumpAndSettle();
    expect(opens, 0);
    await tap(tester, find.text('Mở cuộc tư vấn'));
    expect(opens, 1);
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets(
    'push refresh opens active once; repeated pushes do not duplicate chat',
    (tester) async {
      final r = Repo();
      var opens = 0;
      final events = StreamController<ConsultationPush>.broadcast(sync: true);
      await tester.pumpWidget(
        app(
          ConsultationRequestView(
            sessionId: f.session,
            repository: r,
            pushes: events.stream,
            onChat: (_) async {
              opens++;
              return true;
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      r.value = state(ConsultationStatus.active);
      events.add(
        ConsultationPush(
          'CONSULTATION_STATE',
          f.session,
          f.event,
          ConsultationRole.patient,
        ),
      );
      await tester.pumpAndSettle();
      expect(opens, 1);
      events.add(
        ConsultationPush(
          'CONSULTATION_STATE',
          f.session,
          other,
          ConsultationRole.patient,
        ),
      );
      await tester.pumpAndSettle();
      expect(opens, 1);
      await tester.pumpWidget(const SizedBox());
      await events.close();
    },
  );

  testWidgets('failed reveal read never auto-opens last-known ACTIVE', (
    tester,
  ) async {
    final r = Repo()..held = Completer<ConsultationDetail>();
    final nav = GlobalKey<NavigatorState>();
    var opens = 0;
    await tester.pumpWidget(
      app(
        ConsultationRequestView(
          sessionId: f.session,
          repository: r,
          onChat: (_) async {
            opens++;
            return true;
          },
        ),
        nav: nav,
      ),
    );
    await tester.pump();
    nav.currentState!.push(
      MaterialPageRoute<void>(
        builder: (_) => const Scaffold(body: Text('cover')),
      ),
    );
    r.held!.complete(state(ConsultationStatus.active));
    await tester.pumpAndSettle();
    r.held = null;
    r.failure = const ConsultationFailure(503, 0);
    nav.currentState!.pop();
    await tester.pumpAndSettle();
    expect(opens, 0);
    await tap(tester, find.text('Mở cuộc tư vấn'));
    expect(opens, 0);
    r.failure = null;
    r.value = state(ConsultationStatus.completed);
    await tap(tester, find.text('Mở cuộc tư vấn'));
    expect(opens, 1);
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets(
    'production named waiting route still accepts the original String ID',
    (tester) async {
      final nav = GlobalKey<NavigatorState>();
      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: nav,
          navigatorObservers: [consultationRouteObserver],
          routes: {
            consultationRequestRoute:
                production.kRoutes[consultationRequestRoute]!,
          },
          home: const Scaffold(body: Text('origin')),
        ),
      );
      nav.currentState!.pushNamed(
        consultationRequestRoute,
        arguments: f.session,
      );
      await tester.pumpAndSettle();
      final view = tester.widget<ConsultationRequestView>(
        find.byType(ConsultationRequestView),
      );
      expect(view.sessionId, f.session);
      expect(view.recoveryOwner, isNull);
      // No Auth/main/bootstrap: runtime account is null and the screen makes no live read.
      expect(
        find.textContaining('Phiên đăng nhập đã thay đổi'),
        findsOneWidget,
      );
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'render pending zero confirmation outcomes recovery and errors at 360x640 1.3x',
    (tester) async {
      await tester.runAsync(() async {
        for (final variant in ['regular', '500', '600', '700']) {
          await (FontLoader('SourceSerif4_$variant')..addFont(
                File(
                  'build/SourceSerif4-$variant.ttf',
                ).readAsBytes().then(ByteData.sublistView),
              ))
              .load();
        }
        await (FontLoader(
              'packages/phosphoricons_flutter/PhosphorDuotone',
            )..addFont(
              rootBundle.load(
                'packages/phosphoricons_flutter/lib/fonts/Phosphor-Duotone.ttf',
              ),
            ))
            .load();
      });
      tester.view.physicalSize = const Size(360, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final capture = GlobalKey();
      Future<void> shot(String name) async {
        await tester.pump(const Duration(milliseconds: 200));
        final boundary =
            capture.currentContext!.findRenderObject()!
                as RenderRepaintBoundary;
        await tester.runAsync(() async {
          final img = await boundary.toImage(pixelRatio: 2);
          final data = await img.toByteData(format: ui.ImageByteFormat.png);
          await Directory('docs/dfoi-298-render').create(recursive: true);
          await File(
            'docs/dfoi-298-render/$name.png',
          ).writeAsBytes(data!.buffer.asUint8List());
          img.dispose();
        });
        expect(tester.takeException(), isNull);
      }

      for (final status in [
        ConsultationStatus.pending,
        ConsultationStatus.rejected,
        ConsultationStatus.expired,
        ConsultationStatus.cancelled,
      ]) {
        final r = Repo()..value = state(status);
        var elapsed = Duration.zero;
        await tester.pumpWidget(
          app(
            ConsultationRequestView(
              key: ValueKey(status),
              sessionId: f.session,
              repository: r,
              elapsedNow: () => elapsed,
              eligibility: HubEligibility(),
            ),
            scale: 1.3,
            capture: capture,
          ),
        );
        await tester.pumpAndSettle();
        await shot('${status.name}-360x640-1.3');
        await tester.ensureVisible(
          status == ConsultationStatus.pending
              ? find.text('Hủy yêu cầu')
              : find.text('Đặt lịch với ${r.value.session.pharmacistName}'),
        );
        await tester.pumpAndSettle();
        await shot('${status.name}-actions-360x640-1.3');
        if (status == ConsultationStatus.pending) {
          await tap(tester, find.text('Hủy yêu cầu'));
          await shot('cancel-dialog-360x640-1.3');
          await tap(tester, find.text('Tiếp tục chờ'));
          elapsed = const Duration(seconds: 900);
          r.value = ConsultationDetail(r.value.session, f.now.add(elapsed));
          await tester.pump(const Duration(seconds: 1));
          await tester.pump();
          await tester.drag(
            find.byType(SingleChildScrollView).first,
            const Offset(0, 900),
          );
          await tester.pumpAndSettle();
          expect(find.text('00:00'), findsOneWidget);
          expect(find.text('Đang cập nhật trạng thái…'), findsOneWidget);
          await shot('zero-updating-360x640-1.3');
        }
        if (status == ConsultationStatus.cancelled) {
          await select(tester);
          await shot('recovery-360x640-1.3');
          await sheet(tester);
          await shot('recovery-sheet-360x640-1.3');
          r.createFailure = const ConsultationFailure(503, 4003);
          await tap(tester, find.text('Gửi yêu cầu'));
          await shot('recovery-error-360x640-1.3');
        }
        await tester.pumpWidget(const SizedBox());
      }
    },
  );
}
