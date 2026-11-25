import 'support/render_fonts.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:drfamilyoi_mobile_pharmacist/features/consultation/booking_api.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/consultation_api.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/consultation_eligibility.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/consultation_history.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/consultation_models.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/consultation_repository.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/consultation_routing.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/consultation_runtime.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/rating_screen.dart';
import 'package:drfamilyoi_mobile_pharmacist/prototype/design.dart';
import 'package:drfamilyoi_mobile_pharmacist/screens/consultation/booking_views.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'booking_test.dart' as b;
import 'consultation_test.dart' as f;
import 'consultation_workspace_test.dart' as w;

http.Response response(Object? body, [int status = 200]) => http.Response.bytes(
  utf8.encode(jsonEncode(body)),
  status,
  headers: {'content-type': 'application/json'},
);
Map<String, Object?> covered(
  String source, [
  String end = '2026-10-14T04:00:00Z',
]) => {
  'code': 0,
  'data': {'covered': true, 'source': source, 'package': 'GOLD', 'endsAt': end},
};
ConsultationApi workspace([List<Object?> sessions = const []]) =>
    ConsultationApi(
      client: MockClient((_) async => response(sessions)),
      accessToken: () => 'test-token',
      baseUrl: 'https://example.test',
    );

class Eligibility implements ConsultationEligibilityReader {
  ConsultationCoverage value;
  int reads = 0;
  Eligibility(this.value);
  @override
  Future<ConsultationCoverage> read() async {
    reads++;
    return value;
  }
}

class Bookings extends b.FakeBookings {
  DateTime time = b.serverNow;
  ConsultationFailure? listFailure, joinFailure, slotsFailure;
  Completer<BookingList>? heldList;
  Completer<String>? heldJoin;
  @override
  Future<BookingSlots> slots(String pharmacistId) async {
    if (slotsFailure != null) throw slotsFailure!;
    return super.slots(pharmacistId);
  }

  @override
  Future<BookingList> list({
    BookingStatus? status,
    String sort = 'startsAt',
  }) async {
    lists.add((status, sort));
    if (listFailure != null) throw listFailure!;
    return heldList == null ? BookingList([...items], time) : heldList!.future;
  }

  @override
  Future<String> join(String id) async {
    joins.add(id);
    if (joinFailure != null) throw joinFailure!;
    return heldJoin == null ? f.session : heldJoin!.future;
  }
}

Booking appointment({
  bool canJoin = false,
  String? sessionId,
  String id = b.bookingId,
  BookingStatus status = BookingStatus.confirmed,
  DateTime? start,
  String? name,
  String role = 'PATIENT',
  String patientId = f.patient,
  String pharmacistId = f.pharmacist,
}) {
  final from = start ?? b.serverNow.add(const Duration(minutes: 5, seconds: 1));
  return Booking(
    id: id,
    role: role,
    patientId: patientId,
    patientName: 'Bệnh nhân thử',
    pharmacistId: pharmacistId,
    pharmacistName: name ?? 'DS. Phạm Vy',
    topic: 'Liều Insulin buổi tối',
    status: status,
    startsAt: from,
    endsAt: from.add(const Duration(minutes: 30)),
    createdAt: b.serverNow.subtract(const Duration(days: 1)),
    expiresAt: from,
    canJoin: canJoin,
    sessionId: sessionId,
  );
}

Widget screenApp(
  Widget screen, {
  String route = 's51',
  Object? args,
  double scale = 1,
  GlobalKey? capture,
}) => MaterialApp(
  debugShowCheckedModeBanner: false,
  theme: ThemeData(
    textTheme: GoogleFonts.sourceSerif4TextTheme(),
    colorScheme: ColorScheme.fromSeed(
      seedColor: T.green,
      primary: T.green,
      surface: T.ground,
    ),
  ),
  scaffoldMessengerKey: scaffoldMessengerKey,
  navigatorObservers: [consultationRouteObserver],
  initialRoute: route,
  builder: (context, child) => MediaQuery(
    data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
    child: RepaintBoundary(key: capture, child: child!),
  ),
  onGenerateRoute: (settings) => MaterialPageRoute<dynamic>(
    settings: settings.name == route
        ? RouteSettings(name: route, arguments: args)
        : settings,
    builder: (_) => settings.name == route
        ? screen
        : Scaffold(
            body: Text(
              settings.arguments is ConsultationDestination
                  ? 'chat:${(settings.arguments as ConsultationDestination).detail.session.status.name}'
                  : 'route:${settings.name}',
            ),
          ),
  ),
);

Future<void> snapshot(WidgetTester tester, GlobalKey key, String name) async {
  await tester.pumpAndSettle();
  final boundary =
      key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: 2);
    final bytes = (await image.toByteData(format: ui.ImageByteFormat.png))!;
    final directory = Directory('build/dfoi-300-render');
    await directory.create(recursive: true);
    await File(
      '${directory.path}/$name.png',
    ).writeAsBytes(bytes.buffer.asUint8List());
    image.dispose();
  });
}

void main() {
  setUpAll(loadRenderFonts);
  testWidgets(
    'booking reads time out at 12 seconds without shortening join writes',
    (tester) async {
      final held = Completer<http.Response>();
      var calls = 0;
      final repo = HttpBookingRepository(
        client: MockClient((_) {
          calls++;
          return held.future;
        }),
        baseUrl: Uri.parse('https://example.test'),
        identity: () => const ConsultationIdentity(f.patient, 'test-token'),
      );
      Object? readError, joinError;
      final read = repo.list().then<void>(
        (_) {},
        onError: (Object e) {
          readError = e;
        },
      );
      final join = repo
          .join(b.bookingId)
          .then<void>(
            (_) {},
            onError: (Object e) {
              joinError = e;
            },
          );
      await tester.pump();
      await tester.pump(const Duration(seconds: 11));
      expect(readError, isNull);
      await tester.pump(const Duration(seconds: 1));
      expect(readError, isA<ConsultationFailure>());
      expect(joinError, isNull);
      await tester.pump(const Duration(seconds: 28));
      expect(joinError, isA<ConsultationFailure>());
      expect(calls, 2);
      held.complete(response({}, 503));
      await tester.pump();
      await Future.wait([read, join]);
    },
  );
  final oldFetching = GoogleFonts.config.allowRuntimeFetching;
  GoogleFonts.config.allowRuntimeFetching = false;
  tearDownAll(() => GoogleFonts.config.allowRuntimeFetching = oldFetching);

  for (final source in ['OWN', 'FAMILY']) {
    test(
      'eligibility parses $source, live token and exact exclusive boundary',
      () async {
        var token = 'first';
        final reader = HttpConsultationEligibilityReader(
          client: MockClient((request) async {
            expect(request.method, 'GET');
            expect(
              request.url.toString(),
              'https://example.test/api/v1/consultations/eligibility',
            );
            expect(request.headers['Authorization'], 'Bearer $token');
            return response(covered(source));
          }),
          baseUrl: Uri.parse('https://example.test/nested'),
          identity: () => ConsultationIdentity(f.patient, token),
        );
        final result = await reader.read();
        expect(result.state, CoverageState.covered);
        expect(result.source, source);
        expect(
          result.outsideCoverage(
            result.endsAt!.subtract(const Duration(microseconds: 1)),
          ),
          false,
        );
        expect(result.outsideCoverage(result.endsAt!), true);
        expect(
          result.outsideCoverage(
            result.endsAt!.add(const Duration(seconds: 1)),
          ),
          true,
        );
        token = 'renewed';
        expect((await reader.read()).state, CoverageState.covered);
      },
    );
  }
  test(
    'only explicit complete false is uncovered; all failures are unavailable',
    () async {
      final cases = <(Object?, int, CoverageState)>[
        (
          {
            'code': 0,
            'data': {
              'covered': false,
              'source': null,
              'package': null,
              'endsAt': null,
            },
          },
          200,
          CoverageState.uncovered,
        ),
        ({'code': 4003, 'data': null}, 503, CoverageState.unavailable),
        (covered('OWN'), 404, CoverageState.unavailable),
        (
          {
            'code': 0,
            'data': {'covered': false},
          },
          200,
          CoverageState.unavailable,
        ),
        ({'code': 0, 'data': null}, 200, CoverageState.unavailable),
        (covered('HOST'), 200, CoverageState.unavailable),
        (covered('OWN', '2026-10-14T11:00:00'), 200, CoverageState.unavailable),
        (covered('OWN', 'bad'), 200, CoverageState.unavailable),
        (
          covered('OWN', '2026-02-31T04:00:00Z'),
          200,
          CoverageState.unavailable,
        ),
        ([], 200, CoverageState.unavailable),
      ];
      for (final (body, status, expected) in cases) {
        final reader = HttpConsultationEligibilityReader(
          client: MockClient((_) async => response(body, status)),
          baseUrl: Uri.parse('https://example.test'),
          identity: () => const ConsultationIdentity(f.patient, 'token'),
        );
        expect(
          (await reader.read()).state,
          expected,
          reason: '$body / $status',
        );
      }
      for (final malformed in [true, false]) {
        final reader = HttpConsultationEligibilityReader(
          client: MockClient((_) async {
            if (malformed) return http.Response('{', 200);
            throw const SocketException('offline');
          }),
          baseUrl: Uri.parse('https://example.test'),
          identity: () => const ConsultationIdentity(f.patient, 'token'),
        );
        expect((await reader.read()).state, CoverageState.unavailable);
      }
    },
  );
  test(
    'eligibility timeout, no account, and late account response stay unknown',
    () async {
      var actor = const ConsultationIdentity(f.patient, 'token');
      final held = Completer<http.Response>();
      final reader = HttpConsultationEligibilityReader(
        client: MockClient((_) => held.future),
        baseUrl: Uri.parse('https://example.test'),
        identity: () => actor,
      );
      final pending = reader.read();
      actor = const ConsultationIdentity(f.pharmacist, 'other');
      held.complete(response(covered('OWN')));
      expect((await pending).state, CoverageState.unavailable);
      final noAuth = HttpConsultationEligibilityReader(
        client: MockClient((_) async => throw StateError('must not call')),
        baseUrl: Uri.parse('https://example.test'),
        identity: () => null,
      );
      expect((await noAuth.read()).state, CoverageState.unavailable);
      final timed = HttpConsultationEligibilityReader(
        client: MockClient((_) => Completer<http.Response>().future),
        baseUrl: Uri.parse('https://example.test'),
        identity: () => actor,
        timeout: const Duration(milliseconds: 1),
      );
      expect((await timed.read()).state, CoverageState.unavailable);
    },
  );
  test(
    'workspace retains raw array parser and rejects a response after account change',
    () async {
      var actor = 'a';
      final held = Completer<http.Response>();
      final api = ConsultationApi(
        client: MockClient((_) => held.future),
        accessToken: () => 'token',
        accountId: () => actor,
        baseUrl: 'https://example.test',
      );
      final pending = api.mine('COMPLETED');
      await Future<void>.delayed(Duration.zero);
      actor = 'b';
      held.complete(response([w.session('COMPLETED')]));
      await expectLater(
        pending,
        throwsA(
          isA<ConsultationException>().having((e) => e.status, 'status', 401),
        ),
      );
      expect(
        (await workspace([
          w.session('COMPLETED'),
        ]).mine('COMPLETED')).single.status,
        'COMPLETED',
      );
      final enveloped = ConsultationApi(
        client: MockClient((_) async => response({'code': 0, 'data': []})),
        accessToken: () => 't',
      );
      await expectLater(enveloped.mine('COMPLETED'), throwsA(anything));
    },
  );
  test(
    'history sorts endedAt / startsAt, deduplicates across all bookings and keeps states',
    () {
      final completed = ConsultSession.fromJson({
        ...w.session('COMPLETED'),
        'id': f.session,
        'endedAt': '2026-10-14T04:00:00Z',
      });
      final rows = consultationHistoryEntries(
        [
          appointment(sessionId: f.session),
          appointment(
            id: 'closed',
            status: BookingStatus.rejected,
            start: b.serverNow,
          ),
        ],
        [completed, completed],
        b.serverNow,
      );
      expect(rows.map((e) => e.id), [f.session, 'closed']);
      expect(rows.first.booking!.sessionId, f.session);
      expect(rows.last.sessionId, null);
      expect(rows.last.booking!.status, BookingStatus.rejected);
      final ties = consultationHistoryEntries(
        [
          appointment(id: 'z', status: BookingStatus.expired),
          appointment(id: 'a', status: BookingStatus.cancelled),
        ],
        [],
        b.serverNow,
      );
      expect(ties.map((e) => e.id), ['a', 'z']);
    },
  );
  test(
    'join at exact opening and end honors authority and session resumption',
    () {
      final start = b.serverNow.add(const Duration(minutes: 5));
      final allowed = appointment(start: start, canJoin: true);
      expect(
        bookingJoinAllowed(
          allowed,
          b.serverNow.subtract(const Duration(microseconds: 1)),
        ),
        false,
      );
      expect(bookingJoinAllowed(allowed, b.serverNow), true);
      expect(bookingJoinAllowed(appointment(start: start), b.serverNow), false);
      expect(bookingJoinAllowed(allowed, allowed.endsAt), false);
      expect(
        bookingJoinAllowed(
          appointment(start: start, canJoin: true, sessionId: f.session),
          allowed.endsAt,
        ),
        true,
      );
    },
  );

  testWidgets(
    'S51 history preserves warning badges for cancelled and rejected bookings',
    (tester) async {
      final repo = Bookings()
        ..items = [
          appointment(id: 'cancelled', status: BookingStatus.cancelled),
          appointment(id: 'rejected', status: BookingStatus.rejected),
          appointment(id: 'expired', status: BookingStatus.expired),
        ];
      await tester.pumpWidget(
        screenApp(S51Bookings(repository: repo, workspace: workspace())),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Lịch sử'));
      await tester.pumpAndSettle();
      for (final id in ['cancelled', 'rejected', 'expired']) {
        final row = find.byKey(ValueKey('history-$id'));
        await tester.scrollUntilVisible(row, 160);
        await tester.pumpAndSettle();
        final tag = tester.widget<Tag>(
          find.descendant(of: row, matching: find.byType(Tag)),
        );
        final warning = id != 'expired';
        expect(tag.bg, warning ? T.redTint : T.n200);
        expect(tag.fg, warning ? T.red : T.n600);
      }
      expect(repo.joins, isEmpty);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'S51 boundary refresh, server refusal, in-flight guard, resume and hidden timer',
    (tester) async {
      final repo = Bookings()..items = [appointment()];
      var elapsed = Duration.zero;
      final consultations = f.FakeConsultations()
        ..value = f.detail(ConsultationStatus.active);
      await tester.pumpWidget(
        screenApp(
          S51Bookings(
            repository: repo,
            consultations: consultations,
            workspace: workspace(),
            elapsed: () => elapsed,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Có thể vào phiên từ 10:00.'), findsOneWidget);
      await tester.tap(find.text('Có thể vào phiên từ 10:00.'));
      expect(repo.joins, isEmpty);
      repo.items = [appointment(canJoin: true)];
      repo.time = b.serverNow.add(const Duration(seconds: 1));
      elapsed = const Duration(seconds: 1);
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(repo.lists.length, 2);
      expect(find.text('Vào phiên'), findsOneWidget);
      repo.joinFailure = const ConsultationFailure(409, 4104);
      await tester.ensureVisible(find.text('Vào phiên'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Vào phiên'));
      await tester.pumpAndSettle();
      expect(find.text(bookingError(repo.joinFailure!)), findsOneWidget);
      repo.joinFailure = null;
      repo.heldJoin = Completer<String>();
      await tester.ensureVisible(find.text('Vào phiên'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Vào phiên'));
      await tester.pump();
      await tester.tap(find.text('Đang vào phiên…'));
      expect(repo.joins.length, 2);
      repo.heldJoin!.complete(f.session);
      await tester.pumpAndSettle();
      expect(find.text('chat:active'), findsOneWidget);
      final reads = repo.lists.length;
      await tester.pump(const Duration(hours: 1));
      expect(repo.lists.length, reads);
      Navigator.of(tester.element(find.text('chat:active'))).pop();
      await tester.pumpAndSettle();
      expect(repo.lists.length, greaterThan(reads));
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      final pausedReads = repo.lists.length;
      await tester.pump(const Duration(hours: 1));
      expect(repo.lists.length, pausedReads);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(repo.lists.length, greaterThan(pausedReads));
      await tester.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'S51 join window recovers from failed and stale reads without a pull',
    (tester) async {
      final repo = Bookings()..items = [appointment()];
      var elapsed = Duration.zero;
      var historyReads = 0;
      final history = ConsultationApi(
        client: MockClient((_) async {
          historyReads++;
          return response([]);
        }),
        accessToken: () => 'test-token',
      );
      await tester.pumpWidget(
        screenApp(
          S51Bookings(
            repository: repo,
            workspace: history,
            elapsed: () => elapsed,
          ),
        ),
      );
      await tester.pumpAndSettle();
      repo.heldList = Completer<BookingList>();
      elapsed = const Duration(seconds: 1);
      await tester.pump(const Duration(seconds: 1));
      expect(repo.lists.length, 2);
      expect(find.byType(LinearProgressIndicator), findsNothing);
      expect(historyReads, 1);
      repo.heldList!.completeError(const ConsultationFailure(0, 0));
      repo.heldList = null;
      await tester.pumpAndSettle();
      expect(find.textContaining('Chưa tải được lịch hẹn.'), findsOneWidget);
      elapsed = const Duration(seconds: 3);
      repo.time = b.serverNow.add(elapsed);
      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();
      expect(repo.lists.length, 3);
      expect(find.text('Vào phiên'), findsNothing);
      expect(find.textContaining('Chưa tải được lịch hẹn.'), findsNothing);
      elapsed = const Duration(seconds: 5);
      repo.time = b.serverNow.add(elapsed);
      repo.items = [appointment(canJoin: true)];
      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();
      expect(find.text('Vào phiên'), findsOneWidget);
      expect(repo.lists.length, 4);
      expect(historyReads, 1);
      await tester.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'S51 partial history, authorized completed detail and closed booking without chat',
    (tester) async {
      final repo = Bookings()
        ..items = [appointment(status: BookingStatus.cancelled)];
      final failed = ConsultationApi(
        client: MockClient((_) async => response(null, 503)),
        accessToken: () => 't',
      );
      await tester.pumpWidget(
        screenApp(S51Bookings(repository: repo, workspace: failed)),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Lịch sử'));
      await tester.pumpAndSettle();
      expect(find.text('Chưa tải được các phiên đã kết thúc.'), findsOneWidget);
      expect(find.text('Đã huỷ'), findsOneWidget);
      expect(find.text('Xem phiên tư vấn'), findsNothing);
      expect(find.text('Chưa có lịch sử tư vấn.'), findsNothing);
      await tester.pumpWidget(const SizedBox());

      repo.listFailure = const ConsultationFailure(0, 0);
      final detail = f.FakeConsultations()
        ..value = f.detail(ConsultationStatus.completed);
      await tester.pumpWidget(
        screenApp(
          S51Bookings(
            repository: repo,
            consultations: detail,
            workspace: workspace([
              {
                ...w.session('COMPLETED'),
                'id': f.session,
                'patientId': f.patient,
                'pharmacistAvatarUrl': 'https://example.invalid/pharmacist.png',
              },
            ]),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Lịch sử'));
      await tester.pumpAndSettle();
      expect(find.text('Đã kết thúc'), findsOneWidget);
      final avatar = find.descendant(
        of: find.byKey(ValueKey('history-${f.session}')),
        matching: find.byType(Avatar),
      );
      expect(tester.widget<Avatar>(avatar).url, 'https://example.invalid/pharmacist.png');
      await tester.ensureVisible(find.text('Xem phiên tư vấn'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Xem phiên tư vấn'));
      await tester.pumpAndSettle();
      expect(find.text('chat:completed'), findsOneWidget);
      expect(detail.reads, 1);
      expect(repo.joins, isEmpty);
      await tester.pumpWidget(const SizedBox());
    },
  );
  testWidgets('S51 puts appointments past their end in history even with a linked session', (
    tester,
  ) async {
    final repo = Bookings()
      ..items = [
        appointment(
          start: b.serverNow.subtract(const Duration(days: 23)),
          canJoin: true,
          sessionId: f.session,
        ),
      ];
    await tester.pumpWidget(
      screenApp(S51Bookings(repository: repo, workspace: workspace())),
    );
    await tester.pumpAndSettle();

    expect(find.text('Chưa có lịch hẹn sắp tới.'), findsOneWidget);
    expect(find.byKey(ValueKey('booking-${b.bookingId}')), findsNothing);

    await tester.tap(find.text('Lịch sử'));
    await tester.pumpAndSettle();
    expect(find.text('Đã qua giờ hẹn'), findsOneWidget);
    expect(find.text('Xem phiên tư vấn'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('S51 keeps patient bookings when the account also receives bookings as a pharmacist', (
    tester,
  ) async {
    final repo = Bookings()
      ..items = [
        appointment(),
        appointment(
          id: 'pharmacist-upcoming',
          role: 'PHARMACIST',
          patientId: f.pharmacist,
          pharmacistId: f.patient,
          name: 'Lịch nhận tư vấn',
        ),
        appointment(
          id: 'pharmacist-history',
          role: 'PHARMACIST',
          patientId: f.pharmacist,
          pharmacistId: f.patient,
          status: BookingStatus.cancelled,
        ),
      ];
    await tester.pumpWidget(
      screenApp(S51Bookings(
        repository: repo,
        workspace: workspace(),
        accountId: () => f.patient,
      )),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(ValueKey('booking-${b.bookingId}')), findsOneWidget);
    expect(find.byKey(const ValueKey('booking-pharmacist-upcoming')), findsNothing);
    expect(find.textContaining('Chưa tải được lịch hẹn.'), findsNothing);

    await tester.tap(find.text('Lịch sử'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('history-pharmacist-history')), findsNothing);
    expect(find.text('Chưa có lịch sử tư vấn.'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('S51 discards late booking data from an old account', (
    tester,
  ) async {
    var actor = f.patient;
    final repo = Bookings()..heldList = Completer<BookingList>();
    await tester.pumpWidget(
      screenApp(
        S51Bookings(
          repository: repo,
          workspace: workspace(),
          accountId: () => actor,
        ),
      ),
    );
    await tester.pump();
    actor = f.pharmacist;
    final held = repo.heldList!;
    repo.heldList = null;
    repo.items = [];
    held.complete(BookingList([appointment()], b.serverNow));
    await tester.pumpAndSettle();
    expect(find.text('DS. Phạm Vy'), findsNothing);
    expect(find.text('Chưa có lịch hẹn sắp tới.'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
    'S51 dedup renders one completed row, and a non-completed detail keeps its actual state',
    (tester) async {
      final repo = Bookings()
        ..items = [
          appointment(sessionId: f.session, status: BookingStatus.expired),
        ];
      final details = f.FakeConsultations()
        ..value = f.detail(ConsultationStatus.active);
      await tester.pumpWidget(
        screenApp(
          S51Bookings(
            repository: repo,
            consultations: details,
            workspace: workspace([
              {
                ...w.session('COMPLETED'),
                'id': f.session,
                'patientId': f.patient,
              },
            ]),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Lịch sử'));
      await tester.pumpAndSettle();
      expect(find.text('Đã kết thúc'), findsOneWidget);
      expect(find.text('Hết hạn'), findsNothing);
      await tester.ensureVisible(find.text('Xem phiên tư vấn'));
      await tester.tap(find.text('Xem phiên tư vấn'));
      await tester.pumpAndSettle();
      expect(find.text('chat:active'), findsOneWidget);
      expect(repo.joins, isEmpty);
      await tester.pumpWidget(const SizedBox());
    },
  );
  testWidgets('S51 detail denial never opens a fake chat', (tester) async {
    final repo = Bookings()
      ..items = [
        appointment(sessionId: f.session, status: BookingStatus.expired),
      ];
    final details = f.FakeConsultations()
      ..failure = const ConsultationFailure(403, 0);
    await tester.pumpWidget(
      screenApp(
        S51Bookings(
          repository: repo,
          consultations: details,
          workspace: workspace(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Lịch sử'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Xem phiên tư vấn'));
    await tester.pumpAndSettle();
    expect(find.text('chat:completed'), findsNothing);
    expect(find.text('chat:active'), findsNothing);
    expect(
      find.text(bookingError(const ConsultationFailure(403, 0))),
      findsOneWidget,
    );
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets('S35 discards pending data on account switch and cannot submit', (
    tester,
  ) async {
    var actor = w.patient;
    final held = Completer<http.Response>();
    var reads = 0, writes = 0;
    final api = ConsultationApi(
      client: MockClient((request) async {
        if (request.method == 'POST') {
          writes++;
          return response(null, 201);
        }
        reads++;
        return reads == 1 ? held.future : response([], 401);
      }),
      accessToken: () => 't',
    );
    await tester.pumpWidget(
      screenApp(
        S35(api: api, accountId: () => actor),
        route: 's35',
        args: w.sessionId,
      ),
    );
    await tester.pump();
    actor = f.pharmacist;
    held.complete(response([w.session('COMPLETED')]));
    await tester.pumpAndSettle();
    expect(find.text('Gửi đánh giá'), findsNothing);
    expect(writes, 0);
    expect(find.text('DS Hoàng Mai'), findsNothing);
    expect(find.text(ConsultationApi.expired), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  for (final action in ['back', 'system', 'skip', 'success']) {
    testWidgets('S35 $action returns to origin with compatible result', (
      tester,
    ) async {
      Object? result = 'pending';
      int writes = 0;
      final api = ConsultationApi(
        client: MockClient((request) async {
          if (request.method == 'POST') {
            writes++;
            expect(jsonDecode(request.body)['rating'], 5);
            return response(null, 201);
          }
          return response([w.session('COMPLETED')]);
        }),
        accessToken: () => 't',
        baseUrl: 'https://example.test',
      );
      await tester.pumpWidget(
        MaterialApp(
          scaffoldMessengerKey: scaffoldMessengerKey,
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () async {
                  result = await Navigator.of(context).push<dynamic>(
                    MaterialPageRoute<dynamic>(
                      settings: const RouteSettings(
                        name: 's35',
                        arguments: w.sessionId,
                      ),
                      builder: (_) => S35(api: api, accountId: () => w.patient),
                    ),
                  );
                },
                child: const Text('origin'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('origin'));
      await tester.pumpAndSettle();
      if (action == 'back') {
        await tester.tap(find.byTooltip('Quay lại'));
      } else if (action == 'system') {
        await tester.binding.handlePopRoute();
      } else if (action == 'skip') {
        await tester.ensureVisible(find.text('Bỏ qua'));
        await tester.tap(find.text('Bỏ qua'));
      } else {
        await tester.tap(find.bySemanticsLabel('5 sao'));
        await tester.pump();
        await tester.ensureVisible(find.text('Gửi đánh giá'));
        await tester.tap(find.text('Gửi đánh giá'));
      }
      await tester.pumpAndSettle();
      expect(find.text('origin'), findsOneWidget);
      expect(writes, action == 'success' ? 1 : 0);
      expect(
        result,
        action == 'success'
            ? true
            : action == 'system'
            ? null
            : false,
      );
      await tester.pumpWidget(const SizedBox());
    });
  }
  for (final id in [null, 'invalid']) {
    testWidgets(
      'S35 invalid $id has no fake values or submission and safe fallback',
      (tester) async {
        await tester.pumpWidget(
          screenApp(
            S35(api: workspace()),
            route: 's35',
            args: id,
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Gửi đánh giá'), findsNothing);
        expect(find.text('DS. Hoàng Mai'), findsNothing);
        expect(find.text('Tương tác thuốc'), findsNothing);
        expect(find.text('11 phút 20 giây'), findsNothing);
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(find.text('route:s51'), findsOneWidget);
        await tester.pumpWidget(const SizedBox());
      },
    );
  }
  testWidgets(
    'S35 failed load retries, ACTIVE cannot submit and rated session stays rated',
    (tester) async {
      var body = <Object?>[];
      final api = ConsultationApi(
        client: MockClient((_) async => response(body)),
        accessToken: () => 't',
      );
      await tester.pumpWidget(
        screenApp(
          S35(api: api),
          route: 's35',
          args: w.sessionId,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Không tìm thấy phiên tư vấn.'), findsOneWidget);
      body = [w.session('ACTIVE')];
      await tester.tap(find.text('Thử lại'));
      await tester.pumpAndSettle();
      expect(find.text('Gửi đánh giá'), findsNothing);
      await tester.pumpWidget(const SizedBox());
      body = [
        {...w.session('COMPLETED'), 'rating': 4},
      ];
      await tester.pumpWidget(
        screenApp(
          S35(api: api),
          route: 's35',
          args: w.sessionId,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Bạn đã đánh giá phiên này'), findsOneWidget);
      expect(find.text('Gửi đánh giá'), findsNothing);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'render S51/S55/S35 at 360x640 and 1.3 text scale',
    (tester) async {
      await tester.runAsync(() async {
        for (final variant in ['Duotone', 'Fill']) {
          final loader = FontLoader(
            'packages/phosphoricons_flutter/Phosphor$variant',
          );
          loader.addFont(
            rootBundle.load(
              'packages/phosphoricons_flutter/lib/fonts/Phosphor-$variant.ttf',
            ),
          );
          await loader.load();
        }
      });
      tester.view.physicalSize = const Size(360, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final key = GlobalKey();
      final repo = Bookings()
        ..fee = const ConsultationFee(feeVnd: 60000)
        ..items = [
          appointment(canJoin: true, sessionId: f.session),
          appointment(
            id: 'later',
            start: b.serverNow.add(const Duration(days: 1)),
            name: 'DS. Nguyễn Hoàng Minh Phương',
          ),
          appointment(id: 'requested', status: BookingStatus.requested),
        ];
      await tester.pumpWidget(
        screenApp(
          S51Bookings(repository: repo, workspace: workspace()),
          capture: key,
          scale: 1.3,
        ),
      );
      await snapshot(tester, key, 's51-upcoming-360x640-1.3');
      expect(tester.takeException(), isNull);
      await tester.drag(find.byType(ListView).first, const Offset(0, -300));
      await tester.pumpAndSettle();
      await snapshot(tester, key, 's51-upcoming-scroll-360x640-1.3');
      expect(tester.takeException(), isNull);
      await tester.drag(find.byType(ListView).first, const Offset(0, 1000));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Lịch sử'));
      await tester.pumpAndSettle();
      await snapshot(tester, key, 's51-history-empty-360x640-1.3');
      await tester.pumpWidget(const SizedBox());
      final eligibility = Eligibility(const ConsultationCoverage.unavailable());
      await tester.pumpWidget(
        screenApp(
          S55BookingForm(repository: repo, eligibility: eligibility),
          route: 's55',
          args: const BookingPharmacist(
            f.pharmacist,
            'DS. Nguyễn Hoàng Minh Phương',
          ),
          capture: key,
          scale: 1.3,
        ),
      );
      await snapshot(tester, key, 's55-form-360x640-1.3');
      expect(tester.takeException(), isNull);
      expect(find.text('11:30'), findsOneWidget);
      // S55 loads slots directly since DFOI-308; unavailable subscription
      // eligibility does not create a connection error. Fail the slot read.
      expect(eligibility.reads, 0);
      await tester.pumpWidget(const SizedBox());
      repo.slotsFailure = const ConsultationFailure(0, 0);
      await tester.pumpWidget(
        screenApp(
          S55BookingForm(repository: repo, eligibility: eligibility),
          route: 's55',
          args: const BookingPharmacist(f.pharmacist, 'DS. Nguyễn Hoàng Minh Phương'),
          capture: key,
          scale: 1.3,
        ),
      );
      await tester.pumpAndSettle();
      final retry = find.byKey(const ValueKey('booking-connection-retry'));
      expect(find.byKey(const ValueKey('booking-connection-error')), findsOneWidget);
      await tester.ensureVisible(retry);
      await snapshot(tester, key, 's55-unavailable-360x640-1.3');
      expect(tester.takeException(), isNull);
      repo.slotsFailure = null;
      await tester.tap(retry);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('booking-connection-error')), findsNothing);
      expect(find.text('11:30'), findsOneWidget);
      await snapshot(tester, key, 's55-recovered-360x640-1.3');
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(
        screenApp(
          S35(api: workspace([w.session('COMPLETED')])),
          route: 's35',
          args: w.sessionId,
          capture: key,
          scale: 1.3,
        ),
      );
      await snapshot(tester, key, 's35-rating-360x640-1.3');
      expect(tester.takeException(), isNull);
      await tester.ensureVisible(find.text('Bỏ qua'));
      await tester.pumpAndSettle();
      await snapshot(tester, key, 's35-rating-scroll-360x640-1.3');
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(
        screenApp(
          S51Bookings(repository: repo, workspace: workspace()),
          capture: key,
        ),
      );
      await snapshot(tester, key, 's51-upcoming-360x640-1.0');
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      repo.listFailure = const ConsultationFailure(0, 0);
      await tester.pumpWidget(
        screenApp(
          S51Bookings(
            repository: repo,
            workspace: workspace([
              {
                ...w.session('COMPLETED'),
                'id': f.session,
                'patientId': f.patient,
              },
            ]),
          ),
          capture: key,
          scale: 1.3,
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Lịch sử'));
      await tester.pumpAndSettle();
      await snapshot(tester, key, 's51-history-partial-360x640-1.3');
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(
        screenApp(
          S35(api: workspace()),
          route: 's35',
          capture: key,
          scale: 1.3,
        ),
      );
      await snapshot(tester, key, 's35-invalid-360x640-1.3');
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      eligibility.value = ConsultationCoverage.covered(
        'FAMILY',
        'GOLD',
        DateTime.parse('2026-10-14T04:30:00Z'),
      );
      await tester.pumpWidget(
        screenApp(
          S55BookingForm(repository: repo, eligibility: eligibility),
          route: 's55',
          args: const BookingPharmacist(
            f.pharmacist,
            'DS. Nguyễn Hoàng Minh Phương',
          ),
          capture: key,
          scale: 1.3,
        ),
      );
      await tester.pumpAndSettle();
      final selected = find.byKey(const ValueKey('slot-2026-10-14T11:30:00+07:00'));
      await tester.tap(selected);
      await tester.pump();
      // The pay button stays dimmed while the required topic is empty, and no
      // checkout is requested.
      final pay = find.text('Thanh toán 60.000₫');
      await tester.ensureVisible(pay);
      expect(tester
            .widget<PrimaryButton>(
              find.ancestor(of: find.text('Thanh toán 60.000₫'), matching: find.byType(PrimaryButton)),
            )
            .onTap, isNull);
      await tester.tap(pay);
      await tester.pumpAndSettle();
      expect(find.text('Nhập chủ đề bạn muốn hỏi.'), findsNothing);
      expect(eligibility.reads, 0);
      expect(repo.creates, isEmpty);
      await snapshot(tester, key, 's55-topic-required-360x640-1.3');
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );
}
