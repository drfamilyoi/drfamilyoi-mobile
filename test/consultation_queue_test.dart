import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/consultation_models.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/consultation_repository.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/consultation_queue_controller.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/consultation_routing.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/consultation_runtime.dart';
import 'package:drfamilyoi_mobile_pharmacist/pharmacist/screens/consultation_queue.dart';
import 'package:drfamilyoi_mobile_pharmacist/pharmacist/design.dart' show Btn;
import 'consultation_test.dart' as fixtures;
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/consultation_queue_navigation.dart';

const id = fixtures.session;
const other = fixtures.event;
final now = fixtures.now;
ConsultationPendingRequest request(String key, {int age = 60}) =>
    ConsultationPendingRequest(
      id: key,
      patientId: fixtures.patient,
      patientName: 'Patient',
      topic: 'Topic',
      requestNote: 'Manual note',
      createdAt: now.subtract(Duration(seconds: age)),
      expiresAt: now.add(const Duration(minutes: 14)),
      waitingSeconds: age,
    );

class FakeQueue implements ConsultationQueueRepository {
  @override
  String? accountId = fixtures.pharmacist;
  List<ConsultationPendingRequest> records = [request(id)];
  ConsultationDetail state = fixtures.detail(ConsultationStatus.pending);
  ConsultationFailure? failure, actionFailure;
  Completer<ConsultationDetail>? held;
  Completer<ConsultationPendingPage>? heldRead;
  bool pages = false, looping = false;
  int reads = 0, accepts = 0, rejects = 0;
  List<ConsultationPendingCursor?> cursors = [];
  @override
  Future<ConsultationPendingPage> pending({
    ConsultationPendingCursor? after,
  }) async {
    reads++;
    cursors.add(after);
    if (failure != null) throw failure!;
    if (heldRead != null) return heldRead!.future;
    if (pages) {
      return ConsultationPendingPage(
        after == null ? [request(other)] : [request(id, age: 120)],
        after == null || looping
            ? ConsultationPendingCursor('2026-10-11T23:59:00.123456Z', other)
            : null,
        now,
      );
    }
    return ConsultationPendingPage(List.of(records), null, now);
  }

  @override
  Future<ConsultationDetail> detail(String key) async => state;
  @override
  Future<ConsultationDetail> accept(String key) async {
    accepts++;
    if (actionFailure != null) throw actionFailure!;
    final result = held == null
        ? fixtures.detail(ConsultationStatus.active)
        : await held!.future;
    state = result;
    records = [];
    return result;
  }

  @override
  Future<ConsultationDetail> reject(String key) async {
    rejects++;
    if (actionFailure != null) throw actionFailure!;
    state = held == null
        ? fixtures.detail(ConsultationStatus.rejected)
        : await held!.future;
    records = [];
    return state;
  }
}

void main() {
  testWidgets('slow inbox polling does not chain reads or block reconcile', (
    tester,
  ) async {
    final repo = FakeQueue()..heldRead = Completer<ConsultationPendingPage>();
    final c = ConsultationQueueController(repo);
    c.setVisible(true);
    final joined = c.reconcile();
    // Reconcile explicitly asks for one trailing read. Poll ticks must not keep
    // adding more while either read is slow.
    await tester.pump(const Duration(seconds: 15));
    expect(repo.reads, 1);
    final first = repo.heldRead!;
    repo.heldRead = Completer<ConsultationPendingPage>();
    first.complete(ConsultationPendingPage([request(id)], null, now));
    await tester.pump();
    expect(repo.reads, 2);
    await tester.pump(const Duration(seconds: 15));
    expect(repo.reads, 2);
    final last = repo.heldRead!;
    repo.heldRead = null;
    last.complete(ConsultationPendingPage([request(id)], null, now));
    await tester.pump();
    await joined;
    expect(repo.reads, 2);
    expect(c.canAct, isTrue);
    expect(c.loading, isFalse);
    c.dispose();
  });

  testWidgets(
    'stalled read times out sooner and retry succeeds without replaying writes',
    (tester) async {
      var calls = 0;
      final held = Completer<http.Response>();
      final repo = HttpConsultationRepository(
        baseUrl: Uri.parse('https://unit.test'),
        identity: () =>
            const ConsultationIdentity(fixtures.pharmacist, 'token'),
        client: MockClient((_) {
          calls++;
          if (calls == 1) return held.future;
          return Future.value(
            http.Response(
              jsonEncode({
                'code': 0,
                'data': {
                  'items': [],
                  'nextCursor': null,
                  'serverNow': now.toIso8601String(),
                },
              }),
              200,
            ),
          );
        }),
      );
      final c = ConsultationQueueController(repo);
      final read = c.refresh();
      await tester.pump(const Duration(seconds: 12));
      await read;
      expect(c.loading, isFalse);
      expect(c.busy, isFalse);
      expect(c.error, isNotNull);
      expect(calls, 1);
      await c.refresh();
      expect(c.error, isNull);
      expect(c.canAct, isTrue);
      expect(calls, 2);
      // A late response to the abandoned request cannot undo the retry.
      held.complete(http.Response('{}', 500));
      await tester.pump();
      expect(c.error, isNull);
      c.dispose();
    },
  );

  testWidgets('slow create retains write timeout and is never replayed', (
    tester,
  ) async {
    var calls = 0, finished = false;
    final repo = HttpConsultationRepository(
      baseUrl: Uri.parse('https://unit.test'),
      identity: () => const ConsultationIdentity(fixtures.patient, 'token'),
      client: MockClient((_) {
        calls++;
        return Completer<http.Response>().future;
      }),
    );
    ConsultationFailure? failure;
    final write = repo
        .create(fixtures.pharmacist, 'Topic', null)
        .then<void>(
          (_) {
            finished = true;
          },
          onError: (Object error) {
            failure = error as ConsultationFailure;
            finished = true;
          },
        );
    await tester.pump(const Duration(seconds: 12));
    expect(finished, isFalse);
    await tester.pump(const Duration(seconds: 28));
    await write;
    expect(failure?.uncertain, isTrue);
    expect(calls, 1);
  });

  test(
    'shared transport uses live JWT paired exact cursor and empty decision body',
    () async {
      var token = 'first';
      final calls = <http.Request>[];
      final repo = HttpConsultationRepository(
        client: MockClient((r) async {
          calls.add(r);
          return http.Response(
            jsonEncode({
              'code': 0,
              'data': r.method == 'GET'
                  ? {
                      'items': [],
                      'nextCursor': {
                        'createdAt': '2026-10-12T00:00:00.123456Z',
                        'id': id,
                      },
                      'serverNow': now.toIso8601String(),
                    }
                  : {
                      'session': {
                        ...fixtures.sessionJson(),
                        'status': r.url.path.endsWith('accept')
                            ? 'ACTIVE'
                            : 'REJECTED',
                      },
                      'serverNow': now.toIso8601String(),
                    },
            }),
            200,
          );
        }),
        baseUrl: Uri.parse('https://example.invalid'),
        identity: () => ConsultationIdentity(fixtures.pharmacist, token),
      );
      final first = await repo.pending();
      token = 'second';
      await repo.pending(after: first.nextCursor);
      await repo.accept(id);
      await repo.reject(id);
      expect(calls[1].url.queryParameters, {
        'limit': '20',
        'afterCreatedAt': '2026-10-12T00:00:00.123456Z',
        'afterId': id,
      });
      expect(calls[1].headers['Authorization'], 'Bearer second');
      expect(calls[2].body, isEmpty);
      expect(calls[3].body, isEmpty);
    },
  );
  test('full paging sorted oldest first and restart on refresh', () async {
    final repo = FakeQueue()..pages = true;
    final c = ConsultationQueueController(repo);
    addTearDown(c.dispose);
    await c.refresh();
    expect(c.items.map((e) => e.id), [id, other]);
    expect(repo.reads, 2);
    await c.refresh();
    expect(repo.cursors[2], isNull);
    expect(c.items.length, 2);
  });
  test(
    'nonadvancing cursor fails safely without actionable partial page',
    () async {
      final repo = FakeQueue()
        ..pages = true
        ..looping = true;
      final c = ConsultationQueueController(repo);
      addTearDown(c.dispose);
      await c.refresh();
      expect(c.error?.code, 4008);
      expect(c.items, isEmpty);
      expect(c.canAct, isFalse);
    },
  );
  test('accept double tap and competing reject only send one POST', () async {
    final repo = FakeQueue()..held = Completer();
    final c = ConsultationQueueController(repo);
    addTearDown(c.dispose);
    await c.refresh();
    final action = c.decide(id, accept: true);
    expect(c.canAct, isFalse);
    await c.decide(id, accept: true);
    await c.decide(id, accept: false);
    repo.held!.complete(fixtures.detail(ConsultationStatus.active));
    final result = await action;
    expect(result?.session.id, id);
    expect(repo.accepts, 1);
    expect(repo.rejects, 0);
    expect(c.accepted[id], isNotNull);
    expect(c.items, isEmpty);
  });
  test('Off Duty rejection remains allowed', () async {
    final repo = FakeQueue();
    final c = ConsultationQueueController(repo);
    addTearDown(c.dispose);
    await c.refresh();
    await c.decide(id, accept: false);
    expect(repo.rejects, 1);
    expect(c.items, isEmpty);
    expect(c.accepted, isEmpty);
  });
  test('decline hides a targeted request before the server responds', () async {
    final repo = FakeQueue()..held = Completer();
    final c = ConsultationQueueController(repo);
    addTearDown(c.dispose);
    await c.refresh();
    expect(c.items, hasLength(1));
    final action = c.decide(id, accept: false);
    expect(c.items, isEmpty);
    repo.held!.complete(fixtures.detail(ConsultationStatus.rejected));
    await action;
    expect(c.items, isEmpty);
  });
  for (final status in [
    ConsultationStatus.cancelled,
    ConsultationStatus.expired,
    ConsultationStatus.rejected,
  ]) {
    test(
      '409 ${status.name} reconciles and removes unavailable request',
      () async {
        final repo = FakeQueue()
          ..actionFailure = const ConsultationFailure(409, 4010)
          ..state = fixtures.detail(status)
          ..records = [];
        final c = ConsultationQueueController(repo);
        addTearDown(c.dispose);
        repo.records = [request(id)];
        await c.refresh();
        repo.records = [];
        await c.decide(id, accept: true);
        expect(c.error?.code, 4010);
        expect(c.items, isEmpty);
        expect(c.accepted, isEmpty);
      },
    );
  }
  test(
    'duty conflict retains pending; deliberate rejection succeeds',
    () async {
      final repo = FakeQueue()
        ..actionFailure = const ConsultationFailure(409, 4011);
      final c = ConsultationQueueController(repo);
      addTearDown(c.dispose);
      await c.refresh();
      await c.decide(id, accept: true);
      expect(c.items.length, 1);
      expect(c.error?.code, 4011);
      repo.actionFailure = null;
      await c.decide(id, accept: false);
      expect(c.items, isEmpty);
    },
  );
  test(
    'lost accept response reconciles ACTIVE without repeating POST',
    () async {
      final repo = FakeQueue()
        ..actionFailure = const ConsultationFailure(0, 0)
        ..state = fixtures.detail(ConsultationStatus.active);
      final c = ConsultationQueueController(repo);
      addTearDown(c.dispose);
      await c.refresh();
      repo.records = [];
      final result = await c.decide(id, accept: true);
      expect(result?.session.status, ConsultationStatus.active);
      expect(repo.accepts, 1);
      expect(c.accepted[id], isNotNull);
    },
  );
  test(
    '403 clears private data and disables actions until authorized read',
    () async {
      final repo = FakeQueue();
      final c = ConsultationQueueController(repo);
      addTearDown(c.dispose);
      await c.refresh();
      repo.actionFailure = const ConsultationFailure(403, 4009);
      repo.failure = repo.actionFailure;
      await c.decide(id, accept: true);
      expect(c.items, isEmpty);
      expect(c.canAct, isFalse);
      expect(c.error?.code, 4009);
      repo.failure = null;
      await c.refresh();
      expect(c.canAct, isTrue);
    },
  );
  test(
    'account switch away/back clears and fences late accepted response permanently',
    () async {
      final accounts = StreamController<String?>.broadcast(sync: true);
      final repo = FakeQueue()..held = Completer();
      final c = ConsultationQueueController(repo, accounts: accounts.stream);
      addTearDown(c.dispose);
      addTearDown(accounts.close);
      await c.refresh();
      final action = c.decide(id, accept: true);
      accounts.add('other');
      accounts.add(fixtures.pharmacist);
      repo.held!.complete(fixtures.detail(ConsultationStatus.active));
      expect(await action, isNull);
      expect(c.accepted, isEmpty);
      expect(c.items, isEmpty);
      expect(c.accountValid, isFalse);
    },
  );
  testWidgets(
    'visible refresh coalesces push/reconnect; hidden and disposed stop listeners/timer',
    (tester) async {
      final push = StreamController<ConsultationPush>.broadcast(sync: true),
          reconnect = StreamController<void>.broadcast(sync: true);
      final repo = FakeQueue();
      final c = ConsultationQueueController(
        repo,
        pushes: push.stream,
        reconnections: reconnect.stream,
      );
      c.setVisible(true);
      await tester.pump();
      expect(repo.reads, 1);
      push.add(
        const ConsultationPush(
          'CONSULTATION_MESSAGE',
          id,
          other,
          ConsultationRole.pharmacist,
        ),
      );
      await tester.pump();
      expect(repo.reads, 1);
      repo.heldRead = Completer();
      push.add(
        const ConsultationPush(
          'CONSULTATION_REQUEST',
          id,
          other,
          ConsultationRole.pharmacist,
        ),
      );
      reconnect.add(null);
      reconnect.add(null);
      expect(repo.reads, 2);
      repo.heldRead!.complete(
        ConsultationPendingPage([request(id)], null, now),
      );
      repo.heldRead = null;
      await tester.pump();
      expect(repo.reads, 3);
      await tester.pump(const Duration(seconds: 5));
      expect(repo.reads, 4);
      c.setVisible(false);
      expect(c.polling, isFalse);
      reconnect.add(null);
      await tester.pump(const Duration(seconds: 10));
      expect(repo.reads, 4);
      c.setVisible(true);
      await tester.pump();
      expect(repo.reads, 5);
      c.dispose();
      expect(push.hasListener, isFalse);
      expect(reconnect.hasListener, isFalse);
      await push.close();
      await reconnect.close();
    },
  );
  testWidgets(
    'queue UI shows real fields blocks double taps and retains integration-pending accepted session',
    (tester) async {
      final repo = FakeQueue()..held = Completer();
      ConsultationDestination? destination;
      await tester.pumpWidget(
        MaterialApp(
          home: P15ConsultationQueue(
            repository: repo,
            onAccepted: (d) async {
              destination = d;
              return false;
            },
          ),
        ),
      );
      await tester.pump();
      expect(find.text('BN. Patient'), findsOneWidget);
      expect(find.text('Manual note'), findsOneWidget);
      expect(find.textContaining('1 phút'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('detail-$id')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('accept-$id')));
      // Nút đang xử lý quay liên tục: không pumpAndSettle, chỉ chờ bảng tóm tắt đóng.
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      final button = tester.widget<Btn>(
        find.byKey(const ValueKey('detail-$id')),
      );
      expect(button.onTap, isNull);
      repo.held!.complete(fixtures.detail(ConsultationStatus.active));
      await tester.pump();
      await tester.pump();
      expect(destination?.role, ConsultationRole.pharmacist);
      expect(destination?.detail.session.id, id);
      expect(find.textContaining('chưa sẵn sàng'), findsOneWidget);
      expect(find.text('Đã nhận tư vấn'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'route cover/background stop polling; reveal/resume fetch again',
    (tester) async {
      final repo = FakeQueue(),
          observer = RouteObserver<ModalRoute<dynamic>>(),
          key = GlobalKey<NavigatorState>();
      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: key,
          navigatorObservers: [observer],
          home: P15ConsultationQueue(repository: repo, observer: observer),
        ),
      );
      await tester.pump();
      expect(repo.reads, 1);
      key.currentState!.push(
        MaterialPageRoute<void>(builder: (_) => const Scaffold()),
      );
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 10));
      expect(repo.reads, 1);
      key.currentState!.pop();
      await tester.pumpAndSettle();
      expect(repo.reads, 2);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump(const Duration(seconds: 10));
      expect(repo.reads, 2);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      expect(repo.reads, 3);
      await tester.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'pharmacist request dispatch checks readiness/role/account and reveals existing inbox without duplicates',
    (tester) async {
      final repo = FakeQueue(),
          key = GlobalKey<NavigatorState>(),
          observer = ConsultationQueueRouteObserver();
      final d = ConsultationDestination(
        ConsultationRole.pharmacist,
        ConsultationDestinationKind.requests,
        fixtures.detail(ConsultationStatus.pending),
      );
      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: key,
          navigatorObservers: [observer],
          home: const Scaffold(),
          onGenerateRoute: (settings) => MaterialPageRoute<void>(
            settings: settings,
            builder: (_) => const Scaffold(body: Text('Production inbox')),
          ),
        ),
      );
      Future<bool> dispatch(
        ConsultationDestination target, {
        bool ready = true,
      }) => dispatchPharmacistConsultationRequests(
        target,
        repository: repo,
        ready: () => ready,
        navigator: key.currentState,
        existing: observer.queue,
      );
      expect(await dispatch(d, ready: false), isFalse);
      expect(
        await dispatch(
          ConsultationDestination(
            ConsultationRole.patient,
            ConsultationDestinationKind.requests,
            d.detail,
          ),
        ),
        isFalse,
      );
      repo.accountId = fixtures.patient;
      expect(await dispatch(d), isFalse);
      repo.accountId = fixtures.pharmacist;
      expect(await dispatch(d), isTrue);
      await tester.pumpAndSettle();
      final inbox = observer.queue;
      expect(inbox, isNotNull);
      key.currentState!.push(
        MaterialPageRoute<void>(
          builder: (_) => const Scaffold(body: Text('Cover')),
        ),
      );
      await tester.pumpAndSettle();
      expect(await dispatch(d), isTrue);
      await tester.pumpAndSettle();
      expect(observer.queue, same(inbox));
      expect(find.text('Production inbox'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    },
  );
  test(
    'late pending fetch after dispose cannot publish data or notify',
    () async {
      final repo = FakeQueue()..heldRead = Completer();
      final c = ConsultationQueueController(repo);
      final read = c.refresh();
      c.dispose();
      repo.heldRead!.complete(
        ConsultationPendingPage([request(id)], null, now),
      );
      await read;
      expect(c.items, isEmpty);
      expect(c.accepted, isEmpty);
      expect(c.accountValid, isFalse);
    },
  );
  testWidgets(
    'notification registry absent leaves accepted state and never opens patient/mock chat',
    (tester) async {
      final repo = FakeQueue();
      final key = (
        ConsultationRole.pharmacist,
        ConsultationDestinationKind.chat,
      );
      consultationDestinationHandlers.remove(key);
      await tester.pumpWidget(
        MaterialApp(home: P15ConsultationQueue(repository: repo)),
      );
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('detail-$id')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('accept-$id')));
      await tester.pumpAndSettle();
      expect(find.textContaining('chưa sẵn sàng'), findsOneWidget);
      expect(find.byType(P15ConsultationQueue), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    },
  );
}
