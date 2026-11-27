import 'package:drfamilyoi_mobile_pharmacist/features/consultation/consultation_typing.dart';
import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/consultation_chat_controller.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/consultation_chat_navigation.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/consultation_models.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/consultation_repository.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/consultation_routing.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/consultation_runtime.dart';
import 'package:drfamilyoi_mobile_pharmacist/screens/consultation/consultation_chat_view.dart';
import 'package:drfamilyoi_mobile_pharmacist/screens/consultation/consultation_views.dart';
import 'consultation_test.dart'
    as f
    show
        patient,
        pharmacist,
        session,
        event,
        now,
        detail,
        sessionJson,
        push,
        FakeConsultations;

ConsultationMessage msg(
  String id,
  String sequence, {
  String content = 'Text',
  String sender = f.pharmacist,
}) => ConsultationMessage(
  id: id,
  sessionId: f.session,
  senderId: sender,
  messageType: 'TEXT',
  content: content,
  sequence: sequence,
  createdAt: f.now,
);

class ChatRepo implements ConsultationChatRepository {
  @override
  String? accountId = f.patient;
  ConsultationDetail value = f.detail(ConsultationStatus.active);
  final history = <ConsultationMessage>[];
  final reads = <String>[];
  final sends = <(String, String, String)>[];
  final sentAttachments = <List<String>>[];
  bool failSend = false, saveBeforeFailure = false;
  ConsultationFailure? readFailure, sendFailure;
  Completer<ConsultationMessagePage>? held;
  Completer<void>? heldSend;
  int pageSize = 50;
  @override
  Future<ConsultationMessagePage> messages(
    String id, {
    String after = '0',
  }) async {
    reads.add(after);
    if (held != null) return held!.future;
    if (readFailure != null) throw readFailure!;
    final all = history
        .where((m) => BigInt.parse(m.sequence) > BigInt.parse(after))
        .toList();
    final items = all.take(pageSize).toList();
    return ConsultationMessagePage(
      items,
      items.isEmpty ? after : items.last.sequence,
      all.length > items.length,
      history.isEmpty ? '0' : history.last.sequence,
      value,
    );
  }

  @override
  Future<ConsultationSendResult> sendMessage(
    String sid,
    String id,
    String text, {
    List<String> attachmentIds = const [],
  }) async {
    sends.add((sid, id, text));
    sentAttachments.add(attachmentIds);
    if (heldSend != null) await heldSend!.future;
    if (sendFailure != null) throw sendFailure!;
    var existing = history.where((m) => m.id == id).firstOrNull;
    final duplicate = existing != null;
    if ((!failSend || saveBeforeFailure) && existing == null) {
      existing = msg(
        id,
        '${history.length + 1}',
        content: text,
        sender: accountId!,
      );
      history.add(existing);
    }
    if (failSend) throw const ConsultationFailure(0, 0);
    return ConsultationSendResult(existing!, duplicate, value);
  }
}

class AbortTrackingClient extends http.BaseClient {
  final requests = <http.AbortableRequest>[];
  final aborted = <http.AbortableRequest>[];
  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final pending = request as http.AbortableRequest;
    requests.add(pending);
    await pending.abortTrigger;
    aborted.add(pending);
    throw http.RequestAbortedException(pending.url);
  }
}

class ReceiptChatRepo extends ChatRepo
    implements ConsultationRoomAcknowledgements {
  final entries = <(String, String)>[];
  @override
  Future<void> entered(String sessionId, String sequence) async {
    entries.add((sessionId, sequence));
    throw const ConsultationFailure(
      0,
      0,
    ); // receipt failure must not break chat
  }
}

ConsultationChatController store(
  ChatRepo r, {
  Stream<ConsultationPush>? pushes,
  Stream<void>? reconnect,
  Stream<String?>? accounts,
  ConsultationRole role = ConsultationRole.patient,
}) => ConsultationChatController(
  r,
  sessionId: f.session,
  role: role,
  newId: () => f.event,
  pushes: pushes,
  reconnections: reconnect,
  accounts: accounts,
);
Future<void> flush() async {
  for (var i = 0; i < 20; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

ConsultationDestination dest([
  ConsultationStatus status = ConsultationStatus.active,
]) => ConsultationDestination(
  ConsultationRole.patient,
  ConsultationDestinationKind.chat,
  f.detail(status),
);
void main() {
  test(
    'only visible successfully loaded rooms acknowledge their actual cursor',
    () async {
      final r = ReceiptChatRepo();
      r.history.add(msg('one', '1'));
      final c = store(r);
      await c.refresh();
      expect(r.entries, isEmpty);
      c.setVisible(true);
      await flush();
      expect(r.entries, [(f.session, '1')]);
      expect(c.canCompose, true);
      r.readFailure = const ConsultationFailure(0, 0);
      await c.refresh();
      expect(r.entries.length, 1);
      c.setVisible(false);
      r.readFailure = null;
      await c.refresh();
      expect(r.entries.length, 1);
      c.dispose();
    },
  );
  testWidgets(
    'cancelled reads are scoped and message timeout aborts transport',
    (tester) async {
      final client = AbortTrackingClient();
      var actor = f.patient;
      final repo = HttpConsultationRepository(
        client: client,
        baseUrl: Uri.parse('https://test.invalid'),
        identity: () => ConsultationIdentity(actor, 'test-token'),
      );
      Future<void> ignoreFailure(Future<Object?> operation) async {
        try {
          await operation;
        } on ConsultationFailure {
          /* expected cancellation */
        }
      }

      final first = ignoreFailure(repo.messages(f.session));
      actor = f.pharmacist;
      final second = ignoreFailure(repo.messages(f.session));
      final send = ignoreFailure(repo.sendMessage(f.session, f.event, 'Text'));
      repo.cancelMessageReads(f.session, accountId: f.patient);
      await tester.pump();
      expect(client.aborted, [client.requests[0]]);
      repo.cancelMessageReads(f.session, accountId: f.pharmacist);
      await tester.pump();
      expect(client.aborted, [client.requests[0], client.requests[1]]);
      await tester.pump(const Duration(seconds: 15));
      expect(client.aborted, client.requests);
      expect(client.requests.length, 3);
      await Future.wait([first, second, send]);
    },
  );
  testWidgets(
    'message send fails at 15 seconds without replay; request creation keeps 40 seconds',
    (tester) async {
      final held = Completer<http.Response>();
      var posts = 0;
      final repo = HttpConsultationRepository(
        client: MockClient((request) {
          posts++;
          return held.future;
        }),
        baseUrl: Uri.parse('https://test.invalid'),
        identity: () => const ConsultationIdentity(f.patient, 'test-token'),
      );
      Object? sendError, createError;
      final send = repo
          .sendMessage(f.session, f.event, 'Retry test')
          .then<void>(
            (_) {},
            onError: (Object error) {
              sendError = error;
            },
          );
      final create = repo
          .create(f.pharmacist, 'Separate request', null)
          .then<void>(
            (_) {},
            onError: (Object error) {
              createError = error;
            },
          );
      await tester.pump();
      await tester.pump(const Duration(seconds: 14));
      expect(sendError, isNull);
      await tester.pump(const Duration(seconds: 1));
      expect(sendError, isA<ConsultationFailure>());
      expect(createError, isNull);
      expect(posts, 2);
      await tester.pump(const Duration(seconds: 25));
      expect(
        createError,
        isA<ConsultationFailure>().having(
          (error) => error.uncertain,
          'uncertain create',
          true,
        ),
      );
      expect(posts, 2);
      held.complete(http.Response('{}', 500));
      await tester.pump();
      await Future.wait([send, create]);
    },
  );
  GoogleFonts.config.allowRuntimeFetching = false;
  test(
    'HTTP published message DTOs preserve decimal precision, live JWT and exact content',
    () async {
      var token = 'one';
      final requests = <http.Request>[];
      final message = {
        'id': f.event,
        'sessionId': f.session,
        'senderId': f.patient,
        'messageType': 'TEXT',
        'content': '  Xin chào 😀\n ',
        'sequence': '9007199254740993',
        'createdAt': f.now.toIso8601String(),
      };
      final repo = HttpConsultationRepository(
        client: MockClient((r) async {
          requests.add(r);
          return http.Response(
            jsonEncode({
              'code': 0,
              'data': {
                'session': {...f.sessionJson(), 'status': 'ACTIVE'},
                'serverNow': f.now.toIso8601String(),
                if (r.method == 'GET') ...{
                  'items': [message],
                  'nextAfter': '9007199254740993',
                  'hasMore': false,
                  'highWater': '9007199254740994',
                } else ...{
                  'message': message,
                  'duplicate': true,
                },
              },
            }),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }),
        baseUrl: Uri.parse('https://test.invalid'),
        identity: () => ConsultationIdentity(f.patient, token),
      );
      final page = await repo.messages(f.session, after: '9007199254740992');
      expect(page.nextAfter, '9007199254740993');
      token = 'two';
      final result = await repo.sendMessage(
        f.session,
        f.event,
        message['content']!,
      );
      expect(result.duplicate, true);
      expect(result.message.content, message['content']);
      expect(requests.first.url.queryParameters, {
        'after': '9007199254740992',
        'limit': '50',
      });
      expect(requests.last.headers['Authorization'], 'Bearer two');
      expect(jsonDecode(requests.last.body), {
        'id': f.event,
        'content': message['content'],
        'messageType': 'TEXT',
      });
    },
  );
  test('HTTP chat account fencing and sanitized malformed failures', () async {
    ConsultationIdentity? actor = const ConsultationIdentity(
      f.patient,
      'secret',
    );
    final repo = HttpConsultationRepository(
      client: MockClient((r) async {
        actor = const ConsultationIdentity(f.pharmacist, 'other');
        return http.Response('private upstream', 502);
      }),
      baseUrl: Uri.parse('https://test.invalid'),
      identity: () => actor,
    );
    await expectLater(
      repo.messages(f.session),
      throwsA(
        isA<ConsultationFailure>().having((e) => e.status, 'status', 401),
      ),
    );
  });
  testWidgets(
    'typing: sent at most every 2 s, peer indicator clears after 4 s',
    (tester) async {
      var sent = 0;
      var closed = false;
      final peer = StreamController<void>.broadcast();
      final c = ConsultationChatController(
        ChatRepo(),
        sessionId: f.detail(ConsultationStatus.active).session.id,
        role: ConsultationRole.patient,
        typing: TypingLink(() => sent++, peer.stream, () => closed = true),
      );
      c.setVisible(true);
      await tester.pump();
      c.setDraft('a');
      c.setDraft('ab');
      expect(sent, 1);
      await tester.pump(const Duration(seconds: 2));
      c.setDraft('abc');
      expect(sent, 2);
      peer.add(null);
      await tester.pump();
      expect(c.peerTyping, true);
      await tester.pump(const Duration(seconds: 4));
      expect(c.peerTyping, false);
      c.dispose();
      expect(closed, true);
    },
  );
  test('message validation counts Unicode and preserves whitespace', () async {
    final r = ChatRepo();
    final c = store(r);
    c.setVisible(true);
    await flush();
    for (final text in ['  ', 'x\u0000', '😀' * 4001]) {
      c.setDraft(text);
      expect(await c.send(), false);
    }
    c.setDraft('😀' * 4000);
    expect(await c.send(), true);
    expect(r.sends.single.$3.runes.length, 4000);
    c.dispose();
  });
  test(
    'sending state prevents double POST and disposal fences late save',
    () async {
      final r = ChatRepo()..heldSend = Completer<void>();
      final c = store(r);
      c.setVisible(true);
      await flush();
      c.setDraft('exact');
      final sending = c.send();
      await flush();
      expect(c.items.single.delivery, ConsultationDelivery.sending);
      expect(await c.send(), false);
      expect(r.sends.length, 1);
      c.dispose();
      r.heldSend!.complete();
      await sending;
      expect(c.items, isEmpty);
      expect(c.cursor, '0');
    },
  );
  test(
    'GET pages fully; POST sequence never skips intervening incoming message',
    () async {
      final r = ChatRepo()..pageSize = 1;
      r.history.addAll([msg('a', '1'), msg('b', '2')]);
      final c = store(r);
      c.setVisible(true);
      await flush();
      expect(r.reads, ['0', '1']);
      expect(c.cursor, '2');
      r.history.add(msg('incoming', '3'));
      c.setDraft('  Reply 😀\n ');
      await c.send();
      expect(r.reads.contains('2'), true);
      expect(c.items.map((e) => e.id), ['a', 'b', 'incoming', f.event]);
      expect(c.cursor, '4');
      c.dispose();
    },
  );
  test('failed retry uses exact same UUID session sender content', () async {
    final r = ChatRepo()..failSend = true;
    final c = store(r);
    c.setVisible(true);
    await flush();
    c.setDraft('  Exact 😀\n ');
    await c.send();
    expect(c.items.single.delivery, ConsultationDelivery.failed);
    c.setDraft('different draft');
    r.failSend = false;
    await c.retry(f.event);
    expect(r.sends.length, 2);
    expect(r.sends[0], r.sends[1]);
    expect(c.items.single.delivery, ConsultationDelivery.saved);
    expect(c.draft, 'different draft');
    c.dispose();
  });
  test(
    'retry bypasses stalled GET and ignores its late authorization error',
    () async {
      final r = ChatRepo()..failSend = true;
      final c = store(r);
      c.setVisible(true);
      await flush();
      c.setDraft('Retry without waiting');
      await c.send();
      final oldRead = Completer<ConsultationMessagePage>();
      r.held = oldRead;
      final refresh = c.refresh();
      await flush();
      r.failSend = false;
      r.heldSend = Completer<void>();
      final retry = c.retry(f.event);
      await flush();
      expect(r.sends.length, 2);
      expect(r.sends.first, r.sends.last);
      await c.retry(f.event);
      expect(r.sends.length, 2);
      r.held = null;
      oldRead.completeError(const ConsultationFailure(401, 0));
      await refresh;
      expect(c.accountValid, true);
      expect(c.canCompose, true);
      expect(c.items.single.delivery, ConsultationDelivery.sending);
      r.heldSend!.complete();
      await retry;
      expect(c.items.single.delivery, ConsultationDelivery.saved);
      expect(r.history.length, 1);
      c.dispose();
    },
  );
  test(
    'lost POST response reconciles saved GET UUID without duplicate',
    () async {
      final r = ChatRepo()
        ..failSend = true
        ..saveBeforeFailure = true;
      final c = store(r);
      c.setVisible(true);
      await flush();
      c.setDraft('Exact');
      await c.send();
      expect(c.items.length, 1);
      expect(c.items.single.delivery, ConsultationDelivery.saved);
      await c.retry(f.event);
      expect(r.sends.length, 1);
      c.dispose();
    },
  );
  test(
    'completed history readable; inactive refusal refresh disables composer',
    () async {
      final r = ChatRepo();
      final c = store(r);
      c.setVisible(true);
      await flush();
      r.value = f.detail(ConsultationStatus.completed);
      r.sendFailure = const ConsultationFailure(409, 4013);
      c.setDraft('blocked');
      await c.send();
      expect(c.canCompose, false);
      expect(c.current!.session.status, ConsultationStatus.completed);
      expect(await c.send(), false);
      c.dispose();
    },
  );
  test(
    'exact failed replay can reconcile after completion without new compose',
    () async {
      final r = ChatRepo()..failSend = true;
      final c = store(r);
      c.setVisible(true);
      await flush();
      c.setDraft('old');
      await c.send();
      r.history.add(msg(f.event, '1', content: 'old', sender: f.patient));
      r.value = f.detail(ConsultationStatus.completed);
      r.failSend = false;
      await c.retry(f.event);
      expect(c.items.single.delivery, ConsultationDelivery.saved);
      expect(c.canCompose, false);
      expect(r.sends[0], r.sends[1]);
      c.dispose();
    },
  );
  test('conflicting UUID never offers replay or changes exact text', () async {
    final r = ChatRepo()..sendFailure = const ConsultationFailure(409, 4014);
    final c = store(r);
    c.setVisible(true);
    await flush();
    c.setDraft('original');
    await c.send();
    await c.retry(f.event);
    expect(r.sends.length, 1);
    expect(c.items.single.content, 'original');
    c.dispose();
  });
  test(
    'role-neutral store accepts pharmacist identity without duty gate',
    () async {
      final r = ChatRepo()..accountId = f.pharmacist;
      final c = store(r, role: ConsultationRole.pharmacist);
      c.setVisible(true);
      await flush();
      expect(c.canSend, true);
      c.setDraft('reply');
      await c.send();
      expect(c.items.single.senderId, f.pharmacist);
      c.dispose();
    },
  );
  test(
    'logout clears draft cursor retries and fences late account response even when account returns',
    () async {
      final accounts = StreamController<String?>.broadcast(sync: true);
      final r = ChatRepo();
      final c = store(r, accounts: accounts.stream);
      c.setVisible(true);
      await flush();
      c.setDraft('private draft');
      r.held = Completer();
      final pending = c.refresh();
      r.accountId = null;
      accounts.add(null);
      r.accountId = f.patient;
      accounts.add(f.patient);
      r.held!.complete(
        ConsultationMessagePage([msg('late', '1')], '1', false, '1', r.value),
      );
      await pending;
      expect(c.items, isEmpty);
      expect(c.draft, '');
      expect(c.cursor, '0');
      expect(c.polling, false);
      expect(c.canSend, false);
      c.dispose();
      await accounts.close();
    },
  );
  test('foreign authorized detail or 403 erases visible data', () async {
    final r = ChatRepo();
    final c = store(r);
    c.setVisible(true);
    await flush();
    c.setDraft('private');
    r.value = f.detail(ConsultationStatus.active, owner: f.pharmacist);
    await c.refresh();
    expect(c.current, null);
    expect(c.draft, '');
    expect(c.items, isEmpty);
    c.dispose();
  });
  test(
    'refreshes coalesce pushes/reconnect with no overlap; hidden subscriptions stop',
    () async {
      final pushes = StreamController<ConsultationPush>.broadcast(sync: true);
      final reconnect = StreamController<void>.broadcast(sync: true);
      final r = ChatRepo();
      final c = store(r, pushes: pushes.stream, reconnect: reconnect.stream);
      c.setVisible(true);
      await flush();
      r.held = Completer();
      final pending = c.refresh();
      final before = r.reads.length;
      pushes.add(
        const ConsultationPush(
          'CONSULTATION_MESSAGE',
          f.session,
          f.event,
          ConsultationRole.patient,
        ),
      );
      reconnect.add(null);
      expect(r.reads.length, before);
      final held = r.held!;
      r.held = null;
      held.complete(ConsultationMessagePage([], '0', false, '0', r.value));
      await pending;
      await flush();
      expect(r.reads.length, before + 1);
      c.setVisible(false);
      final hidden = r.reads.length;
      pushes.add(
        const ConsultationPush(
          'CONSULTATION_STATE',
          f.session,
          f.event,
          ConsultationRole.patient,
        ),
      );
      reconnect.add(null);
      await flush();
      expect(r.reads.length, hidden);
      c.setVisible(true);
      await flush();
      expect(r.reads.length, hidden + 1);
      c.dispose();
      await pushes.close();
      await reconnect.close();
    },
  );
  test(
    'nonadvancing hasMore cursor fails without infinite pagination',
    () async {
      final r = ChatRepo()..held = Completer();
      final c = store(r);
      c.setVisible(true);
      r.held!.complete(ConsultationMessagePage([], '0', true, '5', r.value));
      await flush();
      expect(c.error!.code, 4008);
      expect(r.reads.length, 1);
      c.dispose();
    },
  );
  testWidgets('foreground five-second fallback pauses on hidden/dispose', (
    tester,
  ) async {
    final r = ChatRepo();
    final c = store(r);
    c.setVisible(true);
    await tester.pump();
    final count = r.reads.length;
    await tester.pump(const Duration(seconds: 5));
    expect(r.reads.length, count + 1);
    c.setVisible(false);
    await tester.pump(const Duration(seconds: 10));
    expect(r.reads.length, count + 1);
    c.dispose();
    await tester.pump(const Duration(seconds: 10));
    expect(r.reads.length, count + 1);
  });
  testWidgets('Gọi ngay attempts voice once and leaves a usable chat', (
    tester,
  ) async {
    final session = ConsultationSession.fromJson({
      ...f.sessionJson(),
      'status': 'ACTIVE',
      'autoVoice': true,
      'videoAllowed': false,
    });
    final detail = ConsultationDetail(session, f.now);
    final repository = ChatRepo()..value = detail;
    final callAttempts = <bool>[];
    final app = MaterialApp(
      home: PatientConsultationChatView(
        destination: ConsultationDestination(
          ConsultationRole.patient,
          ConsultationDestinationKind.chat,
          detail,
        ),
        repository: repository,
        callPermissions: (video) async {
          callAttempts.add(video);
          return false;
        },
      ),
    );
    await tester.pumpWidget(app);
    await tester.pumpAndSettle();
    expect(callAttempts, [false]);
    expect(find.byTooltip('Gọi video'), findsNothing);
    expect(find.byTooltip('Gọi thoại'), findsOneWidget);
    expect(find.byKey(const ValueKey('consultation-message-input')), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(app);
    await tester.pumpAndSettle();
    expect(callAttempts, [false]);
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets(
    'completed screen renders saved text and disables input/send; account change clears UI',
    (tester) async {
      final r = ChatRepo()..value = f.detail(ConsultationStatus.completed);
      r.history.add(msg('saved', '1', content: 'Synthetic saved history'));
      final accounts = StreamController<String?>.broadcast(sync: true);
      await tester.pumpWidget(
        MaterialApp(
          navigatorObservers: [consultationRouteObserver],
          home: PatientConsultationChatView(
            destination: dest(ConsultationStatus.completed),
            repository: r,
            accounts: accounts.stream,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Synthetic saved history'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('consultation-message-input')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey('consultation-message-send')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey('consultation-complaint')),
        findsOneWidget,
      );
      r.accountId = null;
      accounts.add(null);
      await tester.pump();
      expect(find.text('Synthetic saved history'), findsNothing);
      await tester.pumpWidget(const SizedBox());
      await accounts.close();
    },
  );
  testWidgets(
    'route coverage and background stop fetch; reveal/resume fetch once',
    (tester) async {
      final nav = GlobalKey<NavigatorState>();
      final r = ChatRepo();
      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: nav,
          navigatorObservers: [consultationRouteObserver],
          home: PatientConsultationChatView(destination: dest(), repository: r),
        ),
      );
      await tester.pumpAndSettle();
      final count = r.reads.length;
      nav.currentState!.push(
        MaterialPageRoute<void>(
          builder: (_) => const Scaffold(body: Text('cover')),
        ),
      );
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 10));
      expect(r.reads.length, count);
      nav.currentState!.pop();
      await tester.pumpAndSettle();
      expect(r.reads.length, count + 1);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump(const Duration(seconds: 10));
      expect(r.reads.length, count + 1);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      expect(r.reads.length, count + 2);
      await tester.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'session replacement disposes old store and clears private draft/history',
    (tester) async {
      final first = ChatRepo();
      first.history.add(msg('old', '1', content: 'Old synthetic history'));
      Widget view(ChatRepo r, ConsultationDestination d) => MaterialApp(
        navigatorObservers: [consultationRouteObserver],
        home: PatientConsultationChatView(destination: d, repository: r),
      );
      await tester.pumpWidget(view(first, dest()));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('consultation-message-input')),
        'old draft',
      );
      final oldReads = first.reads.length;
      final otherDetail = ConsultationDetail.fromJson({
        'session': {...f.sessionJson(), 'id': f.event, 'status': 'ACTIVE'},
        'serverNow': f.now.toIso8601String(),
      });
      final second = ChatRepo()..value = otherDetail;
      await tester.pumpWidget(
        view(
          second,
          ConsultationDestination(
            ConsultationRole.patient,
            ConsultationDestinationKind.chat,
            otherDetail,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Old synthetic history'), findsNothing);
      expect(
        tester
            .widget<TextField>(
              find.byKey(const ValueKey('consultation-message-input')),
            )
            .controller!
            .text,
        '',
      );
      await tester.pump(const Duration(seconds: 5));
      expect(first.reads.length, oldReads);
      expect(second.reads.length, 2);
      await tester.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'acceptance and notification share authorized real chat dispatch, immediate return and dedupe',
    (tester) async {
      final nav = GlobalKey<NavigatorState>();
      RouteSettings? top;
      final tracker = ConsultationChatRouteObserver();
      var ready = true;
      var dispatched = 0;
      final r = ChatRepo();
      Future<bool> handler(ConsultationDestination d) =>
          dispatchPatientConsultationChat(
            d,
            repository: r,
            ready: () => ready,
            navigator: nav.currentState,
            top: top,
            existing: tracker.find(d),
          );
      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: nav,
          navigatorObservers: [consultationRouteObserver, tracker],
          onGenerateRoute: (s) {
            if (s.name != consultationChatRoute) return null;
            dispatched++;
            top = s;
            return MaterialPageRoute<void>(
              settings: s,
              builder: (_) => PatientConsultationChatView(
                destination: s.arguments as ConsultationDestination,
                repository: r,
              ),
            );
          },
          home: ConsultationRequestView(
            sessionId: f.session,
            repository: f.FakeConsultations()
              ..value = f.detail(ConsultationStatus.active),
            onChat: handler,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(dispatched, 1);
      expect(find.byType(PatientConsultationChatView), findsOneWidget);
      final router = ConsultationRouter(
        f.FakeConsultations()..value = f.detail(ConsultationStatus.active),
      );
      router.onNavigate = handler;
      router.accountChanged(f.patient);
      router.ready(ConsultationRole.patient);
      router.receive(f.push(type: 'CONSULTATION_MESSAGE'), open: true);
      await tester.pumpAndSettle();
      expect(dispatched, 1);
      nav.currentState!.push(
        MaterialPageRoute<void>(
          builder: (_) => const Scaffold(body: Text('cover chat')),
        ),
      );
      await tester.pumpAndSettle();
      expect(await handler(dest()), true);
      await tester.pumpAndSettle();
      expect(find.text('cover chat'), findsNothing);
      expect(dispatched, 1);
      ready = false;
      expect(await handler(dest()), false);
      ready = true;
      r.accountId = f.pharmacist;
      expect(await handler(dest()), false);
      await router.dispose();
      await tester.pumpWidget(const SizedBox());
    },
  );
}
