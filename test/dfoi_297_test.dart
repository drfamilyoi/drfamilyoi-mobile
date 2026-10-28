import 'package:drfamilyoi_mobile_pharmacist/prototype/design.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/consultation_runtime.dart';
import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/booking_api.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/consultation_controller.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/consultation_eligibility.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/consultation_models.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/consultation_routing.dart';
import 'package:drfamilyoi_mobile_pharmacist/screens/consultation/consultation_views.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'consultation_test.dart' as f;
import 'dfoi_300_test.dart' as previous;
import 'hub_fakes.dart';

ConsultationSession session(
  String id,
  ConsultationStatus status, {
  DateTime? expires,
}) => ConsultationSession(
  id: id,
  patientId: f.patient,
  pharmacistId: f.pharmacist,
  patientName: 'Người thử',
  pharmacistName: 'DS. Nguyễn Hoàng Minh Phương',
  topic: 'Tương tác thuốc',
  requestNote: 'Ghi chú được giữ lại',
  status: status,
  createdAt: f.now,
  expiresAt: expires ?? f.now.add(const Duration(minutes: 15)),
);

class HubRepository extends f.FakeConsultations {
  List<ConsultationSession> own = [];
  DateTime time = f.now;
  ConsultationFailure? directoryFailure, sessionFailure;
  Completer<void>? holdDirectory;
  Completer<ConsultationDetail>? holdCreate;
  final payloads = <(String, String, String?)>[];
  int sessionReads = 0;
  bool longNames = false;
  ConsultationStatus? failedStatus;
  @override
  Future<ConsultationPage<ConsultationPharmacist>> directory({
    String? afterId,
  }) async {
    if (holdDirectory != null) await holdDirectory!.future;
    if (directoryFailure != null) throw directoryFailure!;
    final page = await super.directory(afterId: afterId);
    return ConsultationPage(
      page.items
          .map(
            (p) => ConsultationPharmacist(
              id: p.id,
              name: longNames ? 'DS. Nguyễn Hoàng Minh Phương' : p.name,
              specialties: p.specialties,
              rating: p.rating,
              ratingCount: p.ratingCount,
              onDuty: p.onDuty,
            ),
          )
          .toList(),
      page.nextAfterId,
      page.serverNow,
    );
  }

  @override
  Future<ConsultationPage<ConsultationSession>> sessions({
    String? afterId,
    ConsultationStatus? status,
  }) async {
    sessionReads++;
    if (sessionFailure != null || status == failedStatus) {
      throw sessionFailure ?? const ConsultationFailure(0, 0);
    }
    return ConsultationPage(
      own.where((s) => s.status == status).toList(),
      null,
      time,
    );
  }

  @override
  Future<ConsultationDetail> create(
    String id,
    String topic,
    String? note,
  ) async {
    payloads.add((id, topic, note));
    if (holdCreate != null) {
      creates++;
      return holdCreate!.future;
    }
    return super.create(id, topic, note);
  }
}

Future<void> tap(WidgetTester tester, Finder finder) async {
  await tester.scrollUntilVisible(
    finder,
    130,
    scrollable: find.byType(Scrollable).last,
    maxScrolls: 35,
  );
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Widget hubApp(Widget screen) => MaterialApp(
  navigatorObservers: [consultationRouteObserver],
  home: screen,
  onGenerateRoute: (settings) => MaterialPageRoute<void>(
    settings: settings,
    builder: (_) => Scaffold(body: Text('route:${settings.name}')),
  ),
);

Future<void> start(
  WidgetTester tester,
  HubRepository repo, {
  HubEligibility? coverage,
  HubBookings? bookings,
  bool visible = true,
  Duration Function()? elapsed,
  Future<bool> Function(ConsultationDestination)? chat,
}) async {
  await tester.pumpWidget(
    hubApp(
      S31ConsultationDirectory(
        repository: repo,
        bookings: bookings ?? HubBookings(),
        eligibility: coverage ?? HubEligibility(),
        visible: visible,
        elapsedNow: elapsed,
        onChat: chat,
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> openSheet(WidgetTester tester) =>
    tap(tester, find.byKey(const ValueKey('message-${f.pharmacist}')));
Future<void> stop(WidgetTester tester) => tester.pumpWidget(const SizedBox());

void main() {
  test(
    'slow directory does not delay starting pending and active reads',
    () async {
      final repo = HubRepository()..holdDirectory = Completer<void>();
      final controller = ConsultationController(repo);
      final read = controller.refresh();
      await f.flush();
      expect(repo.sessionReads, 2);
      expect(controller.reading, isTrue);
      repo.holdDirectory!.complete();
      await read;
      expect(controller.pharmacists, isNotEmpty);
      expect(controller.reading, isFalse);
      controller.dispose();
    },
  );
  GoogleFonts.config.allowRuntimeFetching = false;
  testWidgets(
    'request sheet opens with skeleton before eligibility completes',
    (tester) async {
      final repo = HubRepository();
      final coverage = HubEligibility();
      await start(tester, repo, coverage: coverage);
      final held = coverage.held = Completer<ConsultationCoverage>();
      await tester.tap(find.byKey(const ValueKey('message-${f.pharmacist}')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(
        find.byKey(const ValueKey('request-sheet-loading')),
        findsOneWidget,
      );
      expect(find.text('Đóng'), findsOneWidget);
      expect(find.byKey(const ValueKey('consultation-topic')), findsNothing);
      expect(repo.creates, 0);
      held.complete(coverage.value);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('request-sheet-loading')), findsNothing);
      expect(find.byKey(const ValueKey('consultation-topic')), findsOneWidget);
      expect(repo.creates, 0);
      await stop(tester);
    },
  );
  testWidgets('closing loading sheet prevents late eligibility navigation', (
    tester,
  ) async {
    final repo = HubRepository();
    final coverage = HubEligibility();
    await start(tester, repo, coverage: coverage);
    final held = coverage.held = Completer<ConsultationCoverage>();
    await tester.tap(find.byKey(const ValueKey('message-${f.pharmacist}')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    await tester.tap(find.text('Đóng'));
    await tester.pumpAndSettle();
    held.complete(const ConsultationCoverage.uncovered());
    await tester.pumpAndSettle();
    expect(find.text('route:s39'), findsNothing);
    expect(find.byKey(const ValueKey('consultation-topic')), findsNothing);
    expect(repo.creates, 0);
    await stop(tester);
  });
  test(
    'page clock advances locally and reanchors; no state fabrication',
    () async {
      var elapsed = Duration.zero;
      final repo = HubRepository()
        ..own = [session('pending', ConsultationStatus.pending)];
      final c = ConsultationController(repo, elapsedNow: () => elapsed);
      await c.refresh();
      elapsed = const Duration(seconds: 40);
      expect(c.serverTimeFor('pending'), f.now.add(elapsed));
      repo.time = f.now.add(const Duration(minutes: 20));
      await c.refresh();
      expect(c.serverTimeFor('pending'), repo.time);
      expect(c.requests.single.status, ConsultationStatus.pending);
      c.dispose();
    },
  );
  test(
    'directory and session partial failures preserve independent successful reads',
    () async {
      final repo = HubRepository()
        ..directoryFailure = const ConsultationFailure(0, 0)
        ..own = [session('active', ConsultationStatus.active)];
      final c = ConsultationController(repo);
      await c.refresh();
      expect(c.requests.single.id, 'active');
      expect(c.directoryError, isNotNull);
      repo.directoryFailure = null;
      repo.sessionFailure = const ConsultationFailure(0, 0);
      await c.refresh();
      expect(c.pharmacists, hasLength(2));
      expect(c.requests.single.id, 'active');
      expect(c.requestsError, isNotNull);
      c.dispose();
    },
  );
  test('typed recovery draft preserves raw topic and note', () {
    final d = ConsultationRequestDraft.fromSession(
      session('x', ConsultationStatus.rejected),
    );
    expect(d.topic, 'Tương tác thuốc');
    expect(d.note, 'Ghi chú được giữ lại');
  });
  for (final source in ['OWN', 'FAMILY']) {
    testWidgets('$source coverage opens sheet without automatic POST', (
      tester,
    ) async {
      final repo = HubRepository();
      final coverage = HubEligibility()
        ..value = ConsultationCoverage.covered(
          source,
          'GOLD',
          DateTime.utc(2027),
        );
      await start(tester, repo, coverage: coverage);
      await openSheet(tester);
      expect(find.byKey(const ValueKey('consultation-topic')), findsOneWidget);
      expect(repo.creates, 0);
      expect(coverage.reads, greaterThanOrEqualTo(2));
      await stop(tester);
    });
  }
  for (final key in ['message', 'book']) {
    testWidgets('uncovered $key opens its coverage gate before topic entry', (
      tester,
    ) async {
      final repo = HubRepository();
      final coverage = HubEligibility()
        ..value = const ConsultationCoverage.uncovered();
      await start(tester, repo, coverage: coverage);
      await tap(tester, find.byKey(ValueKey('$key-${f.pharmacist}')));
      expect(
        find.text(key == 'book' ? 'route:s55' : 'route:s39'),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('consultation-topic')), findsNothing);
      expect(repo.creates, 0);
      await stop(tester);
    });
  }
  testWidgets('unknown retries and never becomes Gold-required or a form', (
    tester,
  ) async {
    final repo = HubRepository();
    final coverage = HubEligibility()
      ..value = const ConsultationCoverage.unavailable();
    await start(tester, repo, coverage: coverage);
    await openSheet(tester);
    expect(find.byKey(const ValueKey('consultation-topic')), findsNothing);
    expect(find.text('Xem các gói'), findsNothing);
    expect(repo.creates, 0);
    coverage.value = ConsultationCoverage.covered(
      'FAMILY',
      'GOLD',
      DateTime.utc(2027),
    );
    await openSheet(tester);
    expect(find.byKey(const ValueKey('consultation-topic')), findsOneWidget);
    await stop(tester);
  });
  testWidgets(
    'multiple active/pending cards; active uses fresh typed authorized detail after coverage ends',
    (tester) async {
      final repo = HubRepository()
        ..own = [
          session(f.session, ConsultationStatus.active),
          session('pending-a', ConsultationStatus.pending),
          session('pending-b', ConsultationStatus.pending),
        ]
        ..value = f.detail(ConsultationStatus.active);
      ConsultationDestination? destination;
      final coverage = HubEligibility()
        ..value = const ConsultationCoverage.uncovered();
      await start(
        tester,
        repo,
        coverage: coverage,
        chat: (d) async {
          destination = d;
          return true;
        },
      );
      await tap(tester, find.text('Mở chat'));
      expect(repo.reads, 1);
      expect(destination!.detail.session.id, f.session);
      expect(destination!.role, ConsultationRole.patient);
      await tester.drag(find.byType(ListView), const Offset(0, 2000));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('session-pending-b')),
        130,
      );
      await tester.pumpAndSettle();
      await tester.drag(find.byType(ListView), const Offset(0, 400));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('session-pending-a')), findsOneWidget);
      expect(find.byKey(const ValueKey('session-pending-b')), findsOneWidget);
      await stop(tester);
    },
  );
  testWidgets('active refuses foreign authorized-detail mismatch', (
    tester,
  ) async {
    final repo = HubRepository()
      ..own = [session(f.session, ConsultationStatus.active)]
      ..value = f.detail(ConsultationStatus.active, owner: f.event);
    var opened = false;
    await start(
      tester,
      repo,
      chat: (_) async {
        opened = true;
        return true;
      },
    );
    await tap(tester, find.text('Mở chat'));
    expect(opened, isFalse);
    await tester.drag(find.byType(ListView), const Offset(0, 1000));
    await tester.pumpAndSettle();
    expect(find.textContaining('Không có quyền'), findsOneWidget);
    await stop(tester);
  });
  testWidgets('pending opens exact server ID in existing waiting route', (
    tester,
  ) async {
    final repo = HubRepository()
      ..own = [session(f.session, ConsultationStatus.pending)];
    await start(tester, repo);
    await tap(tester, find.text('Xem yêu cầu'));
    final waiting = tester.widget<ConsultationRequestView>(
      find.byType(ConsultationRequestView),
    );
    expect(waiting.sessionId, f.session);
    await stop(tester);
  });
  testWidgets(
    'clock ticks without eligibility polling, zero refreshes and retains PENDING; hidden stops',
    (tester) async {
      var elapsed = Duration.zero;
      final repo = HubRepository()
        ..own = [
          session(
            'p',
            ConsultationStatus.pending,
            expires: f.now.add(const Duration(seconds: 2)),
          ),
        ];
      final coverage = HubEligibility();
      final bookings = HubBookings();
      await start(
        tester,
        repo,
        coverage: coverage,
        bookings: bookings,
        elapsed: () => elapsed,
      );
      final reads = repo.sessionReads, eligibilityReads = coverage.reads;
      elapsed = const Duration(seconds: 1);
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('Còn 0:01'), findsOneWidget);
      expect(repo.sessionReads, reads);
      elapsed = const Duration(seconds: 3);
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();
      expect(repo.sessionReads, greaterThan(reads));
      expect(coverage.reads, eligibilityReads);
      expect(repo.own.single.status, ConsultationStatus.pending);
      await start(
        tester,
        repo,
        coverage: coverage,
        bookings: bookings,
        visible: false,
        elapsed: () => elapsed,
      );
      final hidden = repo.sessionReads;
      await tester.pump(const Duration(seconds: 12));
      expect(repo.sessionReads, hidden);
      await stop(tester);
    },
  );
  testWidgets(
    'booking selects nearest confirmed future in next seven days and keeps s51',
    (tester) async {
      final repo = HubRepository();
      final bookings = HubBookings()
        ..value = BookingList([
          previous.appointment(
            id: 'past',
            start: f.now.subtract(const Duration(minutes: 31)),
          ),
          previous.appointment(
            id: 'far',
            start: f.now.add(const Duration(days: 8)),
          ),
          previous.appointment(
            id: 'later',
            start: f.now.add(const Duration(days: 3)),
          ),
          previous.appointment(
            id: 'near',
            start: f.now.add(const Duration(hours: 1)),
          ),
        ], f.now);
      await start(tester, repo, bookings: bookings);
      expect(find.textContaining('12/10 · 08:00'), findsOneWidget);
      expect(
        find.text(bookingTime(f.now.add(const Duration(days: 3)))),
        findsNothing,
      );
      await tap(tester, find.byKey(const ValueKey('consultation-history')));
      expect(find.text('route:s51'), findsOneWidget);
      await stop(tester);
    },
  );
  testWidgets(
    'hub retains an ongoing booking until its end, matching the appointment list',
    (tester) async {
      var elapsed = Duration.zero;
      final bookings = HubBookings()
        ..value = BookingList([
          previous.appointment(
            start: f.now.subtract(const Duration(minutes: 20)),
            name: 'DS Running',
          ),
          previous.appointment(
            id: 'next',
            start: f.now.add(const Duration(hours: 1)),
            name: 'DS Next',
          ),
        ], f.now);
      await start(
        tester,
        HubRepository(),
        bookings: bookings,
        elapsed: () => elapsed,
      );
      expect(find.textContaining('DS Running'), findsOneWidget);
      expect(
        find.text('Chưa có lịch hẹn đã xác nhận trong 7 ngày tới.'),
        findsNothing,
      );
      elapsed = const Duration(minutes: 10);
      await tester.pump(const Duration(seconds: 1));
      expect(find.textContaining('DS Running'), findsNothing);
      expect(find.textContaining('DS Next'), findsOneWidget);
      await stop(tester);
    },
  );
  testWidgets(
    'booking error preserves pharmacists; duty filter, real specialty, Mới and off-duty booking',
    (tester) async {
      final repo = HubRepository();
      await start(tester, repo, bookings: HubBookings()..fail = true);
      expect(find.text('Chưa tải được lịch hẹn.'), findsOneWidget);
      await tap(
        tester,
        find.descendant(of: find.byType(Chip2), matching: find.text('Tất cả')),
      );
      await tap(tester, find.byKey(const ValueKey('pharmacist-${f.event}')));
      expect(find.text('Mới tham gia'), findsOneWidget);
      expect(find.text('0.0'), findsNothing);
      expect(find.byKey(const ValueKey('message-${f.event}')), findsNothing);
      await tap(tester, find.byKey(const ValueKey('book-${f.event}')));
      expect(find.text('route:s55'), findsOneWidget);
      await stop(tester);
    },
  );
  testWidgets('specialty is a real toggle and empty filters are honest', (
    tester,
  ) async {
    final repo = HubRepository();
    await start(tester, repo);
    await tap(tester, find.text('Dược lâm sàng').first);
    expect(
      find.byKey(const ValueKey('pharmacist-${f.pharmacist}')),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('pharmacist-${f.event}')), findsNothing);
    await stop(tester);
  });
  testWidgets(
    'sheet field errors, Unicode counters and retained dismiss/reopen draft',
    (tester) async {
      final repo = HubRepository();
      await start(tester, repo);
      await openSheet(tester);
      await tap(tester, find.text('Gửi yêu cầu'));
      expect(find.text('Nhập chủ đề từ 1–200 ký tự.'), findsOneWidget);
      expect(repo.creates, 0);
      await tester.enterText(
        find.byKey(const ValueKey('consultation-topic')),
        ' 😀😀 ',
      );
      await tester.enterText(
        find.byKey(const ValueKey('consultation-note')),
        'x' * 2001,
      );
      await tap(tester, find.text('Gửi yêu cầu'));
      expect(find.text('Ghi chú tối đa 2000 ký tự.'), findsOneWidget);
      expect(find.text('2/200'), findsOneWidget);
      await tap(tester, find.text('Đóng'));
      await openSheet(tester);
      expect(
        tester
            .widget<TextField>(find.byKey(const ValueKey('consultation-topic')))
            .controller!
            .text,
        ' 😀😀 ',
      );
      expect(
        tester
            .widget<TextField>(find.byKey(const ValueKey('consultation-note')))
            .controller!
            .text
            .length,
        2001,
      );
      expect(repo.creates, 0);
      await stop(tester);
    },
  );
  testWidgets('request drag handle closes idle sheet and preserves the draft', (
    tester,
  ) async {
    final repo = HubRepository();
    await start(tester, repo);
    await openSheet(tester);
    await tester.enterText(
      find.byKey(const ValueKey('consultation-topic')),
      'Keep this question',
    );
    await tester.enterText(
      find.byKey(const ValueKey('consultation-note')),
      'Keep this note',
    );
    final handle = find.byKey(const ValueKey('request-sheet-drag-handle'));
    await tester.ensureVisible(handle);
    await tester.drag(handle, const Offset(0, 180));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('request-sheet-form')), findsNothing);
    expect(repo.creates, 0);
    await openSheet(tester);
    expect(
      tester
          .widget<TextField>(find.byKey(const ValueKey('consultation-topic')))
          .controller!
          .text,
      'Keep this question',
    );
    expect(
      tester
          .widget<TextField>(find.byKey(const ValueKey('consultation-note')))
          .controller!
          .text,
      'Keep this note',
    );
    await stop(tester);
  });
  testWidgets(
    'single-flight POST routes to waiting and clears the submitted draft',
    (tester) async {
      final repo = HubRepository()
        ..holdCreate = Completer<ConsultationDetail>();
      await start(tester, repo);
      await openSheet(tester);
      await tester.enterText(
        find.byKey(const ValueKey('consultation-topic')),
        '  Liều dùng 😀  ',
      );
      await tester.enterText(
        find.byKey(const ValueKey('consultation-note')),
        '  Ghi chú  ',
      );
      await tap(tester, find.text('Gửi yêu cầu'));
      expect(repo.creates, 1);
      expect(repo.payloads.single, (
        f.pharmacist,
        '  Liều dùng 😀  ',
        '  Ghi chú  ',
      ));
      expect(
        tester
            .widget<TextField>(find.byKey(const ValueKey('consultation-topic')))
            .enabled,
        isFalse,
      );
      final handle = find.byKey(const ValueKey('request-sheet-drag-handle'));
      await tester.ensureVisible(handle);
      await tester.drag(handle, const Offset(0, 180));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('request-sheet-form')), findsOneWidget);
      await tap(tester, find.text('Đang gửi…'));
      expect(repo.creates, 1);
      repo.holdCreate!.complete(f.detail(ConsultationStatus.pending));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<ConsultationRequestView>(
              find.byType(ConsultationRequestView),
            )
            .sessionId,
        f.session,
      );
      Navigator.of(tester.element(find.byType(ConsultationRequestView))).pop();
      await tester.pumpAndSettle();
      await openSheet(tester);
      for (final key in ['consultation-topic', 'consultation-note']) {
        expect(
          tester.widget<TextField>(find.byKey(ValueKey(key))).controller!.text,
          isEmpty,
        );
      }
      await stop(tester);
    },
  );
  for (final code in [4004, 4002]) {
    testWidgets('server $code refusal preserves draft without fake success', (
      tester,
    ) async {
      final repo = HubRepository()
        ..createFailure = ConsultationFailure(403, code);
      await start(tester, repo);
      await openSheet(tester);
      await tester.enterText(
        find.byKey(const ValueKey('consultation-topic')),
        'Tác dụng phụ',
      );
      await tap(tester, find.text('Gửi yêu cầu'));
      expect(repo.creates, 1);
      expect(find.byType(ConsultationRequestView), findsNothing);
      expect(find.byKey(const ValueKey('consultation-topic')), findsOneWidget);
      expect(
        find.textContaining(
          code == 4004 ? 'vừa ngừng trực' : 'Bản ứng dụng này đã cũ',
        ),
        findsWidgets,
      );
      await stop(tester);
    });
  }
  testWidgets('uncertain create never automatically resends or clears guard', (
    tester,
  ) async {
    final repo = HubRepository()
      ..createFailure = const ConsultationFailure(0, 0, uncertain: true);
    await start(tester, repo);
    await openSheet(tester);
    await tester.enterText(
      find.byKey(const ValueKey('consultation-topic')),
      'Tương tác thuốc',
    );
    await tap(tester, find.text('Gửi yêu cầu'));
    await tap(tester, find.text('Gửi yêu cầu'));
    expect(repo.creates, 1);
    await tap(tester, find.text('Đóng'));
    await tap(tester, find.text('Tùy chọn gửi yêu cầu khác'));
    expect(find.text('Gửi yêu cầu mới?'), findsOneWidget);
    await tap(tester, find.text('Quay lại'));
    expect(repo.creates, 1);
    await stop(tester);
  });
  testWidgets('account switch discards old coverage/bookings and sheet data', (
    tester,
  ) async {
    final repo = HubRepository();
    final coverage = HubEligibility();
    final bookings = HubBookings();
    await start(tester, repo, coverage: coverage, bookings: bookings);
    coverage.held = Completer<ConsultationCoverage>();
    bookings.held = Completer<BookingList>();
    repo.accountId = f.event;
    // Rebuild a persistent tab, as the real account shell does.
    await tester.pumpWidget(
      hubApp(
        S31ConsultationDirectory(
          repository: repo,
          eligibility: coverage,
          bookings: bookings,
        ),
      ),
    );
    await tester.pump();
    coverage.held!.complete(const ConsultationCoverage.uncovered());
    bookings.held!.complete(BookingList([], f.now));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('session-${f.session}')), findsNothing);
    expect(find.byKey(const ValueKey('consultation-topic')), findsNothing);
    await stop(tester);
  });
  testWidgets('pull refresh works with short empty content', (tester) async {
    final repo = HubRepository()..empty = true;
    final coverage = HubEligibility();
    final bookings = HubBookings();
    await start(tester, repo, coverage: coverage, bookings: bookings);
    final reads = bookings.reads;
    await tester.drag(find.byType(ListView), const Offset(0, 400));
    await tester.pumpAndSettle();
    expect(bookings.reads, greaterThan(reads));
    expect(find.text('Làm mới'), findsNothing);
    await stop(tester);
  });

  test('active page survives initial pending-page failure', () async {
    final repo = HubRepository()
      ..failedStatus = ConsultationStatus.pending
      ..own = [session('active', ConsultationStatus.active)];
    final c = ConsultationController(repo);
    await c.refresh();
    expect(c.requests.single.id, 'active');
    expect(c.requestsError, isNotNull);
    c.dispose();
  });

  testWidgets(
    'late old-account coverage and bookings cannot overwrite new-account state',
    (tester) async {
      final repo = HubRepository();
      final oldCoverage = Completer<ConsultationCoverage>();
      final oldBookings = Completer<BookingList>();
      final coverage = HubEligibility()..held = oldCoverage;
      final bookings = HubBookings()..held = oldBookings;
      await tester.pumpWidget(
        hubApp(
          S31ConsultationDirectory(
            repository: repo,
            eligibility: coverage,
            bookings: bookings,
          ),
        ),
      );
      await tester.pump();
      repo.accountId = f.event;
      coverage.held = null;
      coverage.value = ConsultationCoverage.covered(
        'FAMILY',
        'GOLD',
        DateTime.utc(2027),
      );
      bookings.held = null;
      await tester.pumpWidget(
        hubApp(
          S31ConsultationDirectory(
            repository: repo,
            eligibility: coverage,
            bookings: bookings,
          ),
        ),
      );
      await tester.pumpAndSettle();
      oldCoverage.complete(const ConsultationCoverage.uncovered());
      oldBookings.complete(
        BookingList([
          previous.appointment(start: f.now.add(const Duration(hours: 1))),
        ], f.now),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('GOLD HEALTH GIA ĐÌNH'), findsOneWidget);
      expect(find.text('Xem các gói'), findsNothing);
      expect(find.textContaining('12/10 · 08:00'), findsNothing);
      await stop(tester);
    },
  );

  testWidgets(
    'account switch during active-detail read prevents chat navigation',
    (tester) async {
      final repo = HubRepository()
        ..own = [session(f.session, ConsultationStatus.active)]
        ..held = Completer<ConsultationDetail>();
      var opened = false;
      await start(
        tester,
        repo,
        chat: (_) async {
          opened = true;
          return true;
        },
      );
      await tap(tester, find.text('Mở chat'));
      repo.accountId = f.event;
      repo.held!.complete(f.detail(ConsultationStatus.active));
      await tester.pumpAndSettle();
      expect(opened, isFalse);
      await stop(tester);
    },
  );

  testWidgets('sheet account switch clears private draft and blocks POST', (
    tester,
  ) async {
    final repo = HubRepository();
    await start(tester, repo);
    await openSheet(tester);
    await tester.enterText(
      find.byKey(const ValueKey('consultation-topic')),
      'Bản nháp của tài khoản trước',
    );
    repo.accountId = f.event;
    await tester.enterText(
      find.byKey(const ValueKey('consultation-note')),
      'Thao tác sau khi đổi tài khoản',
    );
    await tester.pumpAndSettle();
    expect(repo.creates, 0);
    expect(find.byKey(const ValueKey('consultation-topic')), findsNothing);
    await stop(tester);
  });

  testWidgets(
    'background and route reveal refresh eligibility without per-second polling',
    (tester) async {
      final repo = HubRepository();
      final coverage = HubEligibility();
      await start(tester, repo, coverage: coverage);
      final before = coverage.reads;
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump(const Duration(seconds: 10));
      expect(coverage.reads, before);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(coverage.reads, greaterThan(before));
      await stop(tester);
    },
  );

  testWidgets(
    'render hub sheet empty partial loading keyboard at 360x640 and 1.3x',
    (tester) async {
      await tester.runAsync(() async {
        for (final variant in ['regular', '500', '600', '700']) {
          final loader = FontLoader('SourceSerif4_$variant')
            ..addFont(
              File(
                'build/SourceSerif4-$variant.ttf',
              ).readAsBytes().then(ByteData.sublistView),
            );
          await loader.load();
        }
        final loader =
            FontLoader(
              'packages/phosphoricons_flutter/PhosphorDuotone',
            )..addFont(
              rootBundle.load(
                'packages/phosphoricons_flutter/lib/fonts/Phosphor-Duotone.ttf',
              ),
            );
        await loader.load();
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
          await Directory('docs/dfoi-297-render').create(recursive: true);
          await File(
            'docs/dfoi-297-render/$name.png',
          ).writeAsBytes(data!.buffer.asUint8List());
          img.dispose();
        });
        expect(tester.takeException(), isNull);
      }

      final repo = HubRepository()
        ..longNames = true
        ..own = [
          session(f.session, ConsultationStatus.active),
          session('pending', ConsultationStatus.pending),
        ];
      final coverage = HubEligibility();
      final bookings = HubBookings()
        ..value = BookingList([
          previous.appointment(
            start: f.now.add(const Duration(days: 1)),
            name: 'DS. Nguyễn Hoàng Minh Phương',
          ),
        ], f.now);
      for (final scale in [1.0, 1.3]) {
        await tester.pumpWidget(
          previous.screenApp(
            S31ConsultationDirectory(
              repository: repo,
              eligibility: coverage,
              bookings: bookings,
            ),
            route: 's31',
            capture: capture,
            scale: scale,
          ),
        );
        await tester.pumpAndSettle();
        await shot('hub-360x640-$scale');
        await tester.scrollUntilVisible(
          find.byKey(const ValueKey('message-${f.pharmacist}')),
          130,
        );
        await tester.pumpAndSettle();
        await shot('directory-360x640-$scale');
        final held = coverage.held = Completer<ConsultationCoverage>();
        await tester.tap(find.byKey(const ValueKey('message-${f.pharmacist}')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));
        await shot('sheet-loading-360x640-$scale');
        coverage.held = null;
        held.complete(coverage.value);
        await tester.pumpAndSettle();
        await shot('sheet-360x640-$scale');
        if (scale == 1.3) {
          tester.view.viewInsets = const FakeViewPadding(bottom: 260);
          await tester.enterText(
            find.byKey(const ValueKey('consultation-topic')),
            'Tôi muốn hỏi về cách dùng thuốc cùng bữa ăn',
          );
          await tester.pumpAndSettle();
          await tester.ensureVisible(find.text('Gửi yêu cầu'));
          await tester.pumpAndSettle();
          await shot('sheet-keyboard-360x640-1.3');
          tester.view.resetViewInsets();
          repo.createFailure = const ConsultationFailure(409, 4004);
          await tester.pumpAndSettle();
          await tap(tester, find.text('Gửi yêu cầu'));
          await shot('sheet-error-360x640-1.3');
          repo.createFailure = null;
        }
        await stop(tester);
      }
      repo.own = [];
      repo.empty = true;
      await tester.pumpWidget(
        previous.screenApp(
          S31ConsultationDirectory(
            repository: repo,
            eligibility: coverage,
            bookings: HubBookings(),
          ),
          route: 's31',
          capture: capture,
          scale: 1.3,
        ),
      );
      await tester.pumpAndSettle();
      await shot('hub-empty-360x640-1.3');
      await stop(tester);
      repo.empty = false;
      bookings.fail = true;
      coverage.value = const ConsultationCoverage.unavailable();
      await tester.pumpWidget(
        previous.screenApp(
          S31ConsultationDirectory(
            repository: repo,
            eligibility: coverage,
            bookings: bookings,
          ),
          route: 's31',
          capture: capture,
          scale: 1.3,
        ),
      );
      await tester.pumpAndSettle();
      await shot('hub-partial-360x640-1.3');
      await stop(tester);
      repo.directoryFailure = const ConsultationFailure(0, 0);
      repo.sessionFailure = const ConsultationFailure(0, 0);
      for (final scale in [1.0, 1.3]) {
        await tester.pumpWidget(
          previous.screenApp(
            S31ConsultationDirectory(
              repository: repo,
              eligibility: coverage,
              bookings: bookings,
            ),
            route: 's31',
            capture: capture,
            scale: scale,
          ),
        );
        await tester.pumpAndSettle();
        await shot('hub-connection-error-360x640-$scale');
        await stop(tester);
      }
      repo.directoryFailure = null;
      repo.sessionFailure = null;
      repo.holdDirectory = Completer<void>();
      coverage.held = Completer<ConsultationCoverage>();
      await tester.pumpWidget(
        previous.screenApp(
          S31ConsultationDirectory(
            repository: repo,
            eligibility: coverage,
            bookings: HubBookings(),
          ),
          route: 's31',
          capture: capture,
          scale: 1.3,
        ),
      );
      await tester.pump();
      await shot('hub-loading-360x640-1.3');
      await stop(tester);
      repo.holdDirectory!.complete();
      coverage.held!.complete(const ConsultationCoverage.unavailable());
      await tester.pump();
    },
  );
}
