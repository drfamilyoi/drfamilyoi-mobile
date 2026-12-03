import 'package:drfamilyoi_mobile_pharmacist/prototype/design.dart';
import 'hub_fakes.dart';
import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/consultation_models.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/consultation_checkout_api.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/consultation_repository.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/consultation_controller.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/consultation_routing.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/consultation_runtime.dart';
import 'package:drfamilyoi_mobile_pharmacist/screens/consultation/consultation_views.dart';

const patient = '11111111-1111-1111-1111-111111111111';
const pharmacist = '22222222-2222-2222-2222-222222222222';
const session = '33333333-3333-3333-3333-333333333333';
const event = '44444444-4444-4444-4444-444444444444';
final now = DateTime.utc(2026, 10, 12);
ConsultationDetail detail(
  ConsultationStatus status, {
  String owner = patient,
}) => ConsultationDetail(
  ConsultationSession(
    id: session,
    patientId: owner,
    pharmacistId: pharmacist,
    patientName: 'Patient',
    pharmacistName: 'DS Test',
    topic: 'Topic',
    status: status,
    createdAt: now,
    expiresAt: now.add(const Duration(minutes: 15)),
  ),
  now,
);
Map<String, dynamic> sessionJson() => {
  'id': session,
  'patientId': patient,
  'pharmacistId': pharmacist,
  'patientName': 'Patient',
  'pharmacistName': 'DS Test',
  'topic': 'Topic',
  'requestNote': null,
  'status': 'PENDING',
  'createdAt': now.toIso8601String(),
  'expiresAt': now.add(const Duration(minutes: 15)).toIso8601String(),
};
Map<String, dynamic> push({
  String role = 'PATIENT',
  String type = 'CONSULTATION_STATE',
}) => {
  'type': type,
  'session_id': session,
  'event_id': event,
  'recipient_role': role,
  'status': 'ACTIVE',
  'route_id': 'patient.consultationChat',
};

class FakeConsultations implements ConsultationRepository {
  @override
  String? accountId = patient;
  ConsultationDetail value = detailFixture(ConsultationStatus.pending);
  ConsultationFailure? failure;
  ConsultationFailure? createFailure, cancelFailure;
  bool empty = false;
  Completer<ConsultationDetail>? held;
  int reads = 0, creates = 0, cancels = 0;
  @override
  Future<ConsultationPage<ConsultationPharmacist>> directory({
    String? afterId,
  }) async {
    if (failure != null) throw failure!;
    if (empty) return ConsultationPage([], null, now);
    return ConsultationPage(
      const [
        ConsultationPharmacist(
          id: pharmacist,
          name: 'DS Test',
          specialties: ['Dược lâm sàng'],
          rating: 4.5,
          ratingCount: 2,
          onDuty: true,
          fee: ConsultationFee(feeVnd: 45000),
        ),
        ConsultationPharmacist(
          id: event,
          name: 'Off Duty',
          specialties: [],
          rating: 0,
          ratingCount: 0,
          onDuty: false,
        ),
      ],
      null,
      now,
    );
  }

  @override
  Future<ConsultationPage<ConsultationSession>> sessions({
    String? afterId,
    ConsultationStatus? status,
  }) async => ConsultationPage(
    value.session.status == status ? [value.session] : [],
    null,
    now,
  );
  @override
  Future<ConsultationDetail> detail(String id) async {
    reads++;
    if (failure != null) throw failure!;
    return held == null ? value : held!.future;
  }

  @override
  Future<ConsultationDetail> create(
    String id,
    String topic,
    String? note,
  ) async {
    creates++;
    if (createFailure != null) throw createFailure!;
    if (failure != null) throw failure!;
    return value;
  }

  @override
  Future<ConsultationDetail> cancel(String id) async {
    cancels++;
    if (cancelFailure != null) throw cancelFailure!;
    if (failure != null) throw failure!;
    value = detailValue(ConsultationStatus.cancelled);
    return value;
  }

  ConsultationDetail detailValue(ConsultationStatus s) => detailFixture(s);
}

ConsultationDetail detailFixture(ConsultationStatus s) => detail(s);
Future<void> flush() async {
  for (var i = 0; i < 15; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

/// Dược sĩ vào ca giữa chừng; ghi lại cursor của mỗi lần đọc danh sách.
class PagedDirectory extends FakeConsultations {
  final cursors = <String?>[];
  final nextPage = Completer<void>();
  bool expireCursor = false;

  @override
  Future<ConsultationPage<ConsultationPharmacist>> directory({String? afterId}) async {
    cursors.add(afterId);
    final page = await super.directory();
    if (afterId == null) {
      return ConsultationPage([page.items.first], null, now, nextCursor: 'next');
    }
    if (expireCursor) throw const ConsultationFailure(410, 4401);
    await nextPage.future;
    return page;
  }
}

class DutyChanging extends FakeConsultations {
  bool onDuty = false;
  final cursors = <String?>[];
  @override
  Future<ConsultationPage<ConsultationPharmacist>> directory({
    String? afterId,
  }) async {
    cursors.add(afterId);
    return ConsultationPage(
      [
        ConsultationPharmacist(
          id: pharmacist,
          name: 'DS Test',
          specialties: const [],
          rating: 0,
          ratingCount: 0,
          onDuty: onDuty,
        ),
      ],
      null,
      now,
      snapshotCursor: 'snap-${cursors.length}',
    );
  }
}

void main() {
  test('directory fetches one page then appends ranked results once per cursor', () async {
    final repo = PagedDirectory();
    final controller = ConsultationController(repo);
    addTearDown(controller.dispose);
    await controller.refresh();
    expect(repo.cursors, [null]);
    expect(controller.pharmacists.map((p) => p.id), [pharmacist]);
    expect(controller.hasMorePharmacists, isTrue);

    final loading = controller.loadMorePharmacists();
    await controller.loadMorePharmacists();
    expect(repo.cursors, [null, 'next']);
    repo.nextPage.complete();
    await loading;

    expect(controller.pharmacists.map((p) => p.id), [pharmacist, event]);
    expect(controller.hasMorePharmacists, isFalse);
  });

  test('expired directory cursor restarts at the first page', () async {
    final repo = PagedDirectory()..expireCursor = true;
    final controller = ConsultationController(repo);
    addTearDown(controller.dispose);
    await controller.refresh();
    await controller.loadMorePharmacists();
    expect(repo.cursors, [null, 'next', null]);
    expect(controller.pharmacists.map((p) => p.id), [pharmacist]);
    expect(controller.morePharmacistsError, isNull);
  });
  GoogleFonts.config.allowRuntimeFetching = false;
  test(
    'cancel versus accept conflict immediately refetches current server state',
    () async {
      final repo = FakeConsultations();
      final c = ConsultationController(repo, sessionId: session);
      await c.refresh();
      repo.value = detail(ConsultationStatus.active);
      repo.cancelFailure = const ConsultationFailure(409, 4006);
      await c.cancel();
      expect(repo.cancels, 1);
      expect(c.current!.session.status, ConsultationStatus.active);
      c.dispose();
    },
  );
  test(
    'coverage and stale duty errors survive successful directory refresh',
    () async {
      final repo = FakeConsultations();
      final c = ConsultationController(repo);
      await c.refresh();
      c.select(pharmacist);
      repo.createFailure = const ConsultationFailure(403, 4002);
      await c.submit('topic', null);
      await flush();
      expect(c.error!.code, 4002);
      c.select(pharmacist);
      repo.createFailure = const ConsultationFailure(409, 4004);
      await c.submit('topic', null);
      await flush();
      expect(c.error!.code, 4004);
      expect(c.selectedId, isNull);
      c.dispose();
    },
  );
  test(
    'reconnect starts a fresh read and account change clears visible data',
    () async {
      final repo = FakeConsultations();
      final reconnects = StreamController<void>.broadcast(sync: true);
      final accounts = StreamController<String?>.broadcast(sync: true);
      final c = ConsultationController(
        repo,
        sessionId: session,
        reconnections: reconnects.stream,
        accounts: accounts.stream,
      );
      c.setVisible(true);
      await flush();
      repo.value = detail(ConsultationStatus.rejected);
      reconnects.add(null);
      await flush();
      expect(c.current!.session.status, ConsultationStatus.rejected);
      repo.accountId = event;
      accounts.add(event);
      expect(c.current, isNull);
      expect(c.error!.status, 401);
      expect(c.polling, isFalse);
      c.dispose();
      await reconnects.close();
      await accounts.close();
    },
  );
  test(
    'late controller read after disposal/account switch never exposes response',
    () async {
      for (final dispose in [true, false]) {
        final repo = FakeConsultations()
          ..held = Completer<ConsultationDetail>();
        final c = ConsultationController(repo, sessionId: session);
        final read = c.refresh();
        if (dispose) {
          c.dispose();
        } else {
          repo.accountId = event;
        }
        repo.held!.complete(detail(ConsultationStatus.active));
        await read;
        expect(c.current, isNull);
        if (!dispose) c.dispose();
      }
    },
  );
  testWidgets(
    'empty and failed directory have explicit states without sample pharmacists',
    (tester) async {
      final repo = FakeConsultations()..empty = true;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: S31ConsultationDirectory(
              repository: repo,
              eligibility: HubEligibility(),
              bookings: HubBookings(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      // Từ khi ghim thanh "Danh sách dược sĩ" (4dd8543), dòng báo nằm ở sliver riêng dưới mép màn test 800×600:
      // cuộn tới rồi mới kiểm, để vẫn kiểm được là người dùng thấy nó khi cuộn xuống.
      await tester.ensureVisible(
        find.textContaining('Không có dược sĩ phù hợp', skipOffstage: false),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('Không có dược sĩ phù hợp'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      repo.failure = const ConsultationFailure(502, 4008);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: S31ConsultationDirectory(
              repository: repo,
              eligibility: HubEligibility(),
              bookings: HubBookings(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      // Thẻ yêu cầu đang chờ ở đầu trang: kiểm trước khi cuộn xuống phần báo lỗi.
      expect(find.byKey(const ValueKey('session-$session')), findsOneWidget);
      await tester.ensureVisible(
        find.textContaining('Chưa cập nhật được danh sách', skipOffstage: false),
      );
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Chưa cập nhật được danh sách'),
        findsOneWidget,
      );
      expect(find.text('Thử lại'), findsWidgets);
      expect(
        find.byKey(const ValueKey('pharmacist-$pharmacist'), skipOffstage: false),
        findsNothing,
      );
      await tester.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'waiting cancel button saves state and lifecycle stops/restarts fallback',
    (tester) async {
      final repo = FakeConsultations();
      await tester.pumpWidget(
        MaterialApp(
          home: ConsultationRequestView(sessionId: session, repository: repo),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('15:00'), findsOneWidget);
      expect(find.textContaining('15 phút'), findsOneWidget);
      expect(find.textContaining('18 giây'), findsNothing);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      final reads = repo.reads;
      await tester.pump(const Duration(seconds: 10));
      expect(repo.reads, reads);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      expect(repo.reads, reads + 1);
      await tester.ensureVisible(find.text('Hủy yêu cầu'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Hủy yêu cầu'));
      await tester.pumpAndSettle();
      expect(repo.cancels, 0);
      await tester.tap(find.byKey(const ValueKey('confirm-cancel')));
      await tester.pumpAndSettle();
      expect(repo.cancels, 1);
      expect(find.text('Yêu cầu đã hủy'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    },
  );
  test(
    'ranked directory and session repository pagination use independent cursor parameters',
    () async {
      final paths = <Uri>[];
      final repo = HttpConsultationRepository(
        baseUrl: Uri.parse('https://unit.test'),
        identity: () => const ConsultationIdentity(patient, 'fake'),
        client: MockClient((request) async {
          paths.add(request.url);
          return http.Response(
            jsonEncode({
              'code': 0,
              'data': {
                'items': request.url.path.endsWith('/pharmacists')
                    ? [
                        {
                          'id': pharmacist,
                          'name': 'DS Test',
                          'specialties': ['Clinical'],
                          'rating': 4.5,
                          'ratingCount': 2,
                          'onDuty': true,
                        },
                      ]
                    : [sessionJson()],
                'nextAfterId': event,
                'nextCursor': null,
                'snapshotCursor': 'browse',
                'serverNow': now.toIso8601String(),
              },
            }),
            200,
          );
        }),
      );
      expect(
        (await repo.directory(afterId: event)).items.single.onDuty,
        isTrue,
      );
      expect(paths.single.queryParameters, {'limit': '24', 'ranking': 'ranked-v1', 'cursor': event});
      final page = await repo.sessions(
        afterId: session,
        status: ConsultationStatus.pending,
      );
      expect(page.nextAfterId, event);
      expect(paths.last.queryParameters, {
        'limit': '100',
        'afterId': session,
        'status': 'PENDING',
      });
    },
  );
  test(
    'failed notification fetch retries on readiness, and malformed events are ignored',
    () async {
      final repo = FakeConsultations()
        ..failure = const ConsultationFailure(0, 0);
      final router = ConsultationRouter(repo);
      router.accountChanged(patient);
      var navigations = 0;
      router.onNavigate = (_) async {
        navigations++;
        return true;
      };
      router.ready(ConsultationRole.patient);
      router.receive({...push(), 'session_id': 'bad'}, open: true);
      router.receive(push(), open: true);
      await flush();
      expect(navigations, 0);
      repo.failure = null;
      await router.retryPending();
      expect(navigations, 1);
      await router.dispose();
    },
  );
  test(
    'HTTP DTOs, live JWT, exact routes, trimmed body and account fencing',
    () async {
      var identity = const ConsultationIdentity(patient, 'first');
      final requests = <http.Request>[];
      final repo = HttpConsultationRepository(
        baseUrl: Uri.parse('https://unit.test'),
        identity: () => identity,
        client: MockClient((req) async {
          requests.add(req);
          return http.Response(
            jsonEncode({
              'code': 0,
              'data': {
                'session': sessionJson(),
                'serverNow': now.toIso8601String(),
              },
            }),
            200,
          );
        }),
      );
      await repo.create(pharmacist, '  Topic  ', '  ');
      expect(requests.single.url.path, '/api/v1/consultations');
      expect(jsonDecode(requests.single.body), {
        'pharmacistId': pharmacist,
        'topic': 'Topic',
        'requestNote': null,
      });
      identity = const ConsultationIdentity(patient, 'rotated');
      await repo.cancel(session);
      expect(requests.last.headers['Authorization'], 'Bearer rotated');
      expect(requests.last.url.path, '/api/v1/consultations/$session/cancel');
      expect(requests.last.body, isEmpty);
      final held = Completer<http.Response>();
      final fenced = HttpConsultationRepository(
        baseUrl: Uri.parse('https://unit.test'),
        identity: () => identity,
        client: MockClient((_) => held.future),
      );
      final pending = fenced.detail(session);
      identity = const ConsultationIdentity(event, 'other');
      held.complete(
        http.Response(
          jsonEncode({
            'code': 0,
            'data': {
              'session': sessionJson(),
              'serverNow': now.toIso8601String(),
            },
          }),
          200,
        ),
      );
      await expectLater(
        pending,
        throwsA(
          isA<ConsultationFailure>().having((e) => e.status, 'status', 401),
        ),
      );
    },
  );
  test(
    'HTTP auth, coverage, outage, stale duty, malformed response and uncertain POST',
    () async {
      for (final entry in [
        (401, 0),
        (403, 4002),
        (503, 4003),
        (409, 4004),
        (502, 4008),
      ]) {
        final repo = HttpConsultationRepository(
          baseUrl: Uri.parse('https://unit.test'),
          identity: () => const ConsultationIdentity(patient, 'fake'),
          client: MockClient(
            (_) async => http.Response(
              jsonEncode({'code': entry.$2, 'data': null}),
              entry.$1,
            ),
          ),
        );
        await expectLater(
          repo.create(pharmacist, 'topic', null),
          throwsA(
            isA<ConsultationFailure>().having((e) => e.code, 'code', entry.$2),
          ),
        );
      }
      final repo = HttpConsultationRepository(
        baseUrl: Uri.parse('https://unit.test'),
        identity: () => const ConsultationIdentity(patient, 'fake'),
        client: MockClient((_) async => throw http.ClientException('offline')),
      );
      await expectLater(
        repo.create(pharmacist, 'topic', null),
        throwsA(
          isA<ConsultationFailure>().having(
            (e) => e.uncertain,
            'uncertain',
            true,
          ),
        ),
      );
      await expectLater(
        repo.detail('bad/id'),
        throwsA(isA<ConsultationFailure>()),
      );
      final noAuth = HttpConsultationRepository(
        baseUrl: Uri.parse('https://unit.test'),
        identity: () => null,
        client: MockClient((_) async => fail('must not call HTTP')),
      );
      await expectLater(
        noAuth.detail(session),
        throwsA(isA<ConsultationFailure>()),
      );
    },
  );
  test(
    'directory selection and Unicode validation, no automatic uncertain resubmit',
    () async {
      final repo = FakeConsultations();
      final c = ConsultationController(repo);
      await c.refresh();
      c.select(event);
      expect(c.selectedId, isNull);
      c.select(pharmacist);
      await c.submit(' ', null);
      expect(repo.creates, 0);
      await c.submit(List.filled(201, '💊').join(), null);
      expect(repo.creates, 0);
      await c.submit('topic', List.filled(2001, 'x').join());
      expect(repo.creates, 0);
      expect(await c.submit(List.filled(200, '💊').join(), null), isNotNull);
      await flush();
      repo.failure = const ConsultationFailure(0, 0, uncertain: true);
      await c.submit('topic', null);
      expect(c.uncertainCreate, isTrue);
      await c.submit('topic', null);
      expect(repo.creates, 2);
      c.dispose();
    },
  );
  for (final status in ConsultationStatus.values) {
    test(
      'authoritative transition ${status.name}; terminal polling stops',
      () async {
        final repo = FakeConsultations();
        final c = ConsultationController(repo, sessionId: session);
        c.setVisible(true);
        await flush();
        repo.value = detail(status);
        await c.refresh();
        expect(c.current!.session.status, status);
        expect(c.polling, status == ConsultationStatus.pending);
        c.setVisible(false);
        expect(c.polling, isFalse);
        c.dispose();
      },
    );
  }
  testWidgets(
    '5 second fallback, foreground push, hidden/disposed and no overlap',
    (tester) async {
      final repo = FakeConsultations(),
          pushes = StreamController<ConsultationPush>.broadcast(sync: true);
      final c = ConsultationController(
        repo,
        sessionId: session,
        pushes: pushes.stream,
      );
      c.setVisible(true);
      await tester.pump();
      expect(repo.reads, 1);
      await tester.pump(const Duration(seconds: 5));
      expect(repo.reads, 2);
      repo.held = Completer<ConsultationDetail>();
      pushes.add(
        const ConsultationPush(
          'CONSULTATION_STATE',
          session,
          event,
          ConsultationRole.patient,
        ),
      );
      await tester.pump();
      expect(repo.reads, 3);
      await tester.pump(const Duration(seconds: 10));
      expect(repo.reads, 3);
      repo.value = detail(ConsultationStatus.active);
      repo.held!.complete(repo.value);
      repo.held = null;
      await tester.pump();
      expect(c.polling, isFalse);
      c.setVisible(false);
      final count = repo.reads;
      await tester.pump(const Duration(seconds: 10));
      expect(repo.reads, count);
      c.dispose();
      await pushes.close();
      await tester.pump(const Duration(seconds: 10));
      expect(repo.reads, count);
    },
  );
  test(
    'cancel saves authoritative cancellation and does not repeat terminal mutation',
    () async {
      final repo = FakeConsultations();
      final request = ConsultationController(repo, sessionId: session);
      await request.refresh();
      await request.cancel();
      expect(repo.cancels, 1);
      expect(request.current!.session.status, ConsultationStatus.cancelled);
      await request.cancel();
      expect(repo.cancels, 1);
      request.dispose();
    },
  );
  test(
    'cold routing waits for auth, refetches hints, dedupes refresh but permits tap',
    () async {
      final repo = FakeConsultations();
      final r = ConsultationRouter(repo);
      var navigations = 0, refreshes = 0;
      r.events.listen((_) => refreshes++);
      r.onNavigate = (d) async {
        navigations++;
        expect(d.kind, ConsultationDestinationKind.request);
        return true;
      };
      r.receive(push(), open: false);
      r.receive(push(), open: false);
      r.receive(push(), open: true);
      expect(navigations, 0);
      r.accountChanged(patient);
      r.ready(ConsultationRole.patient);
      await flush();
      expect(navigations, 1);
      expect(refreshes, 1);
      expect(
        decodeConsultationPayload(consultationLocalPayload(push())),
        push(),
      );
      expect(decodeConsultationPayload('dose_1__Drug'), isNull);
      expect(decodeConsultationPayload('consultation:bad'), isNull);
      await r.dispose();
    },
  );
  test(
    'foreign owner, wrong role, account change in flight and unavailable teammate route',
    () async {
      final repo = FakeConsultations();
      final r = ConsultationRouter(repo);
      var navigations = 0;
      r.onNavigate = (_) async {
        navigations++;
        return true;
      };
      r.accountChanged(patient);
      r.ready(ConsultationRole.patient);
      r.receive(push(role: 'PHARMACIST'), open: true);
      await flush();
      expect(repo.reads, 0);
      repo.value = detail(ConsultationStatus.active, owner: event);
      r.receive(push(), open: true);
      await flush();
      expect(navigations, 0);
      repo.held = Completer<ConsultationDetail>();
      r.receive(push(), open: true);
      await flush();
      repo.accountId = event;
      r.accountChanged(event);
      r.ready(ConsultationRole.patient);
      repo.value = detail(ConsultationStatus.active);
      repo.held!.complete(repo.value);
      await flush();
      expect(navigations, 0);
      await r.dispose();
      repo.held = null;
      repo.accountId = pharmacist;
      repo.value = detail(ConsultationStatus.active);
      final p = ConsultationRouter(repo);
      p.accountChanged(pharmacist);
      p.ready(ConsultationRole.pharmacist);
      p.onNavigate = (_) async => false;
      p.receive(push(role: 'PHARMACIST'), open: true);
      await flush();
      p.onNavigate = (d) async {
        expect(d.role, ConsultationRole.pharmacist);
        expect(d.kind, ConsultationDestinationKind.chat);
        navigations++;
        return true;
      };
      await p.retryPending();
      expect(navigations, 1);
      await p.dispose();
    },
  );
  testWidgets('directory renders real duty and validates the form', (
    tester,
  ) async {
    // Earlier cancellation tests intentionally start a per-account cooldown.
    // This independent form-validation scenario uses its own patient.
    const formPatient = '55555555-5555-4555-8555-555555555555';
    final repo = FakeConsultations()
      ..accountId = formPatient
      ..value = detail(ConsultationStatus.pending, owner: formPatient);
    await tester.pumpWidget(
      MaterialApp(
        navigatorObservers: [consultationRouteObserver],
        home: Scaffold(
          body: S31ConsultationDirectory(
            repository: repo,
            eligibility: HubEligibility(),
            bookings: HubBookings(),
            quotes: (id) async => ConsultationQuote(
              id ?? pharmacist,
              'DS Test',
              const ConsultationFee(feeVnd: 45000, priceVersion: 1),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final allPharmacists = find.text('Tất cả').last;
    await tester.ensureVisible(allPharmacists);
    await tester.pumpAndSettle();
    await tester.tap(allPharmacists);
    await tester.pumpAndSettle();
    // Hàng chuyên khoa cuộn ngang cũng là một Scrollable: chỉ cuộn trang (dọc).
    final page = find.byWidgetPredicate((w) => w is Scrollable && w.axisDirection == AxisDirection.down).first;
    await tester.scrollUntilVisible(find.byKey(const ValueKey('book-$event')), 220, scrollable: page);
    expect(find.byKey(const ValueKey('book-$event')), findsOneWidget);
    expect(find.byKey(const ValueKey('message-$event')), findsNothing);

    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('message-$pharmacist')),
      -220,
      scrollable: page,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('message-$pharmacist')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Tiếp tục thanh toán · 45.000₫'));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<PrimaryButton>(
            find.ancestor(
              of: find.text('Tiếp tục thanh toán · 45.000₫'),
              matching: find.byType(PrimaryButton),
            ),
          )
          .onTap,
      isNull,
    );
    await tester.tap(find.text('Tiếp tục thanh toán · 45.000₫'));
    await tester.pump();
    expect(repo.creates, 0);
    expect(find.textContaining('Nhập chủ đề'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets('accepted request uses typed handoff and never prototype chat', (
    tester,
  ) async {
    final repo = FakeConsultations()..value = detail(ConsultationStatus.active);
    ConsultationDestination? opened;
    await tester.pumpWidget(
      MaterialApp(
        navigatorObservers: [consultationRouteObserver],
        home: ConsultationRequestView(
          sessionId: session,
          repository: repo,
          onChat: (d) async {
            opened = d;
            return true;
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(opened!.detail.session.id, session);
    expect(opened!.role, ConsultationRole.patient);
    expect(find.text('Dược sĩ đã chấp nhận'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('showing the directory again reads a fresh snapshot, so a pharmacist going on duty appears', (tester) async {
    final repo = DutyChanging()..value = detailFixture(ConsultationStatus.completed); // không có yêu cầu đang chờ
    final c = ConsultationController(repo);
    c.setVisible(true);
    await tester.pump();
    expect(c.pharmacists.single.onDuty, isFalse);
    repo.onDuty = true;
    c.setVisible(false);
    c.setVisible(true);
    await tester.pump();
    expect(c.pharmacists.single.onDuty, isTrue);
    expect(repo.cursors, everyElement(isNull)); // luôn là snapshot mới, không đọc lại snapshot cũ
    await c.reconcile(refreshDirectory: true);
    expect(repo.cursors.last, isNull);
    c.setVisible(false);
    c.dispose();
  });
}
