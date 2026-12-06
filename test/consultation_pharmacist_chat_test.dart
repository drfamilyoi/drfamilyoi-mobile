// DFOI-241: p19 trên bộ chat chung (ConsultationChatController vai dược sĩ) và handler
// (pharmacist, chat) của registry. Fake hoàn toàn, không Supabase, không mạng.
import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:drfamilyoi_mobile_pharmacist/features/consultation/consultation_api.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/consultation_models.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/consultation_routing.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/consultation_workspace_navigation.dart';
import 'package:drfamilyoi_mobile_pharmacist/pharmacist/screens/consult_room.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/orders/prescription_purchase.dart';
import 'package:drfamilyoi_mobile_pharmacist/pharmacist/screens/consultation_queue.dart';
import 'package:drfamilyoi_mobile_pharmacist/pharmacist/design.dart' as pharm;

import 'consultation_chat_test.dart' show ChatRepo, msg;
import 'consultation_queue_test.dart' show FakeQueue;
import 'consultation_test.dart' as f show patient, pharmacist, session, event, detail, sessionJson;

ConsultationDestination _dest([ConsultationStatus status = ConsultationStatus.active]) =>
    ConsultationDestination(ConsultationRole.pharmacist, ConsultationDestinationKind.chat, f.detail(status));

ChatRepo _repo() => ChatRepo()..accountId = f.pharmacist;

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 5; i++) {
    await tester.pump();
  }
}

/// Navigator giống chế độ dược sĩ: route tracker + RouteObserver riêng, p19 dựng bằng [p19].
Widget _app(
  GlobalKey<NavigatorState> key, {
  ConsultationWorkspaceRouteObserver? routes,
  RouteObserver<ModalRoute<dynamic>>? observer,
  Widget Function(RouteSettings)? p19,
  Widget home = const Scaffold(body: Text('Home')),
}) =>
    MaterialApp(
      navigatorKey: key,
      navigatorObservers: [?routes, ?observer],
      home: home,
      onGenerateRoute: (s) => MaterialPageRoute<void>(
        settings: s,
        builder: (_) => s.name == 'p19'
            ? (p19?.call(s) ?? Scaffold(body: Text('p19 ${workspaceSessionId(s.arguments)}')))
            : const Scaffold(body: Text('Cover')),
      ),
    );

int _p19Count(WidgetTester tester) =>
    find.textContaining('p19 ', skipOffstage: false).evaluate().length;

class _PrescriptionForSession extends PrescriptionPurchaseApi {
  final loads = <String>[];

  @override
  Future<PrescriptionRequest?> forSession(String sessionId) async {
    loads.add(sessionId);
    if (loads.length == 1) throw StateError('network unavailable');
    return PrescriptionRequest(
      id: 'rx',
      sessionId: sessionId,
      createdAt: DateTime(2026, 12, 2),
      status: 'REVIEWING',
      pharmacy: (name: 'Nhà thuốc', address: '12 Nguyễn Trãi'),
      lines: const [PrescriptionLine(name: 'Thuốc kiểm tra', classification: 'ETC')],
    );
  }
}

void main() {
  GoogleFonts.config.allowRuntimeFetching = false;

  group('pharmacist chat handler', () {
    testWidgets('refuses when not ready, wrong role/kind, or the session/account is not the current pharmacist',
        (tester) async {
      final key = GlobalKey<NavigatorState>(), routes = ConsultationWorkspaceRouteObserver();
      await tester.pumpWidget(_app(key, routes: routes));
      final repo = _repo();
      Future<bool> dispatch(ConsultationDestination d, {bool ready = true, String? user = f.pharmacist}) =>
          dispatchPharmacistConsultationChat(d,
              repository: repo, ready: () => ready, userId: user, navigator: key.currentState);

      expect(await dispatch(_dest(), ready: false), isFalse);
      expect(await dispatch(_dest(), user: null), isFalse);
      expect(await dispatch(_dest(), user: f.patient), isFalse); // người đăng nhập không phải dược sĩ của phiên
      expect(
          await dispatch(ConsultationDestination(
              ConsultationRole.patient, ConsultationDestinationKind.chat, f.detail(ConsultationStatus.active))),
          isFalse);
      expect(
          await dispatch(ConsultationDestination(
              ConsultationRole.pharmacist, ConsultationDestinationKind.requests, f.detail(ConsultationStatus.active))),
          isFalse);
      repo.accountId = f.patient; // repository đã sang tài khoản khác
      expect(await dispatch(_dest()), isFalse);
      expect(
          await dispatchPharmacistConsultationChat(_dest(),
              repository: _repo(), ready: () => true, userId: f.pharmacist, navigator: null),
          isFalse);
      await tester.pumpAndSettle();
      expect(_p19Count(tester), 0);
      expect(find.text('Home'), findsOneWidget);
    });

    testWidgets('opens p19 with the same session id and reveals it instead of pushing a duplicate', (tester) async {
      final key = GlobalKey<NavigatorState>(), routes = ConsultationWorkspaceRouteObserver();
      await tester.pumpWidget(_app(key, routes: routes));
      Future<bool> dispatch() => dispatchPharmacistConsultationChat(_dest(),
          repository: _repo(),
          ready: () => true,
          userId: f.pharmacist,
          navigator: key.currentState,
          existing: routes.find(f.session));

      // Trả true ngay, không chờ route p19 đóng lại.
      expect(await dispatch(), isTrue);
      await tester.pumpAndSettle();
      final room = routes.find(f.session);
      expect(room, isNotNull);
      final args = room!.settings.arguments as ConsultationDestination;
      expect(args.detail.session.id, f.session);
      expect(find.text('p19 ${f.session}'), findsOneWidget);

      // p19 bị một màn khác che: mở lại đúng route đó, không đẩy bản thứ hai.
      key.currentState!.pushNamed('p20');
      await tester.pumpAndSettle();
      expect(find.text('Cover'), findsOneWidget);
      expect(await dispatch(), isTrue);
      await tester.pumpAndSettle();
      expect(find.text('Cover'), findsNothing);
      expect(routes.find(f.session), same(room));
      expect(_p19Count(tester), 1);

      // Đang mở sẵn: không đẩy thêm.
      expect(await dispatch(), isTrue);
      await tester.pumpAndSettle();
      expect(_p19Count(tester), 1);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('prescription chat switches to the prescription without leaving the workspace', (tester) async {
      final key = GlobalKey<NavigatorState>();
      final routes = ConsultationWorkspaceRouteObserver();
      await tester.pumpWidget(_app(
        key,
        routes: routes,
        p19: (_) => P19Chat(repository: _repo()),
      ));

      final chat = openPharmacistWorkspace(
        key.currentState!,
        f.session,
        routes: routes,
        prescription: const Text('Kiểm tra toa thuốc'),
      );
      await tester.pumpAndSettle();
      expect(routes.find(f.session), isNotNull);
      expect(find.byKey(const ValueKey('consultation-message-input')).hitTestable(), findsOneWidget);
      await tester.tap(find.text('Toa thuốc'));
      await tester.pumpAndSettle();
      expect(find.text('Kiểm tra toa thuốc').hitTestable(), findsOneWidget);
      expect(routes.find(f.session), isNotNull);
      await tester.tap(find.text('Trò chuyện'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('consultation-message-input')).hitTestable(), findsOneWidget);
      key.currentState!.pop();
      await tester.pumpAndSettle();
      await chat;
    });

    testWidgets('a p19 opened from p17 with a String id is the same workspace', (tester) async {
      final key = GlobalKey<NavigatorState>(), routes = ConsultationWorkspaceRouteObserver();
      await tester.pumpWidget(_app(key, routes: routes));
      key.currentState!.pushNamed('p19', arguments: f.session);
      await tester.pumpAndSettle();
      final room = routes.find(f.session);
      key.currentState!.pushNamed('p24', arguments: f.session);
      await tester.pumpAndSettle();
      // Bấm push CONSULT_ENDED đi đường này.
      openPharmacistWorkspace(key.currentState!, f.session, routes: routes);
      await tester.pumpAndSettle();
      expect(routes.find(f.session), same(room));
      expect(_p19Count(tester), 1);
      expect(routes.find(f.event), isNull);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('accepting in p15 opens p19 for that same session', (tester) async {
      final key = GlobalKey<NavigatorState>(), routes = ConsultationWorkspaceRouteObserver();
      final queue = FakeQueue();
      await tester.pumpWidget(_app(key,
          routes: routes,
          home: P15ConsultationQueue(
            repository: queue,
            onAccepted: (d) => dispatchPharmacistConsultationChat(d,
                repository: _repo(),
                ready: () => true,
                userId: f.pharmacist,
                navigator: key.currentState,
                existing: routes.find(d.detail.session.id)),
          )));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('detail-${f.session}')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('accept-${f.session}')));
      await tester.pumpAndSettle();
      expect(queue.accepts, 1);
      expect(find.text('p19 ${f.session}'), findsOneWidget);
      expect(find.textContaining('chưa sẵn sàng', skipOffstage: false), findsNothing);
      await tester.pumpWidget(const SizedBox());
    });
  });

  testWidgets('opening a session by id restores the prescription and prefills its pharmacy address', (tester) async {
    final key = GlobalKey<NavigatorState>();
    final repo = _repo()
      ..value = ConsultationDetail(
        ConsultationSession.fromJson({
          ...f.sessionJson(),
          'status': 'ACTIVE',
          'prescriptionPurchaseId': 'rx',
        }),
        DateTime.utc(2026, 12, 2),
      );
    final api = _PrescriptionForSession();
    await tester.pumpWidget(_app(
      key,
      p19: (_) => P19Chat(repository: repo, prescriptionApi: api),
    ));
    unawaited(openPharmacistWorkspace(key.currentState!, f.session));
    await tester.pumpAndSettle();
    expect(find.text('Toa thuốc'), findsOneWidget);
    expect(api.loads, isEmpty);
    await tester.tap(find.text('Toa thuốc'));
    await tester.pumpAndSettle();
    expect(find.text('Chưa tải được toa thuốc.'), findsOneWidget);
    await tester.tap(find.text('Tải lại toa thuốc'));
    await tester.pumpAndSettle();
    expect(find.text('Thuốc kiểm tra'), findsOneWidget);
    expect(find.text('12 Nguyễn Trãi'), findsOneWidget);
    expect(api.loads, [f.session, f.session]);
    final address = find.byKey(const ValueKey('rx-counter-address'));
    await tester.ensureVisible(address);
    await tester.enterText(address, '15 Nguyễn Trãi');
    await tester.tap(find.text('Trò chuyện'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Quay lại'));
    await tester.pumpAndSettle();
    expect(find.text('Bỏ phần đã nhập?'), findsOneWidget);
    await tester.tap(find.text('Ở lại'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Toa thuốc'));
    await tester.pumpAndSettle();
    expect(find.text('15 Nguyễn Trãi'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('session opened by id without prescriptionPurchaseId (BE DTO) still finds its prescription', (tester) async {
    final key = GlobalKey<NavigatorState>();
    final repo = _repo()
      ..value = ConsultationDetail(
        ConsultationSession.fromJson({...f.sessionJson(), 'status': 'ACTIVE'}),
        DateTime.utc(2026, 12, 2),
      );
    final api = _PrescriptionForSession()..loads.add('warm-up'); // bỏ lượt lỗi đầu
    await tester.pumpWidget(_app(
      key,
      p19: (_) => P19Chat(repository: repo, prescriptionApi: api),
    ));
    unawaited(openPharmacistWorkspace(key.currentState!, f.session));
    await tester.pumpAndSettle();
    expect(api.loads, ['warm-up', f.session]);
    await tester.tap(find.text('Toa thuốc'));
    await tester.pumpAndSettle();
    expect(find.text('Thuốc kiểm tra'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  group('p19 chat', () {
    late ChatRepo repo;
    late StreamController<ConsultationPush> pushes;
    late int ends;

    setUp(() {
      repo = _repo()
        ..history.addAll([
          msg('aaaaaaaa-0000-4000-8000-000000000001', '1', content: 'Chào dược sĩ', sender: f.patient),
          msg('aaaaaaaa-0000-4000-8000-000000000002', '2', content: 'Chào chị, tôi nghe đây'),
        ]);
      pushes = StreamController<ConsultationPush>.broadcast();
      ends = 0;
    });
    tearDown(() => pushes.close());

    ConsultationApi api() => ConsultationApi(
          baseUrl: 'https://be.test',
          accessToken: () => 'tok',
          client: MockClient((r) async {
            expect(r.url.path, '/api/v1/consultations/${f.session}/end');
            ends++;
            repo.value = f.detail(ConsultationStatus.completed); // máy chủ đã đóng phiên
            return http.Response.bytes(
                utf8.encode(jsonEncode({
                  'id': f.session,
                  'status': 'COMPLETED',
                  'topic': 'Topic',
                  'patientId': f.patient,
                  'pharmacistId': f.pharmacist,
                  'patientName': 'Patient',
                  'pharmacistName': 'DS Test',
                })),
                200);
          }),
        );

    Future<GlobalKey<NavigatorState>> open(WidgetTester tester, Object args) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      final key = GlobalKey<NavigatorState>(), observer = RouteObserver<ModalRoute<dynamic>>();
      await tester.pumpWidget(_app(key,
          observer: observer,
          p19: (_) => P19Chat(
                observer: observer,
                repository: repo,
                api: api(),
                pushes: pushes.stream,
                reconnections: const Stream<void>.empty(),
                accounts: const Stream<String?>.empty(),
              )));
      key.currentState!.pushNamed('p19', arguments: args);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await _settle(tester);
      return key;
    }

    testWidgets(
      'renders history from the shared repository and sends with the composer',
      (tester) async {
        await open(tester, _dest());
        expect(find.text('Chào dược sĩ'), findsOneWidget);
        expect(find.text('Chào chị, tôi nghe đây'), findsOneWidget);
        expect(find.text('Patient'), findsOneWidget);
        expect(find.text('Đang tư vấn'), findsOneWidget);
        final record = find.byKey(const ValueKey('p19-shortcut-p20'));
        expect(tester.widget<InkWell>(record).onTap, isNotNull);
        expect(
          find.ancestor(
            of: record,
            matching: find.byWidgetPredicate(
              (widget) => widget is Material && widget.color == pharm.T.primary,
            ),
          ),
          findsNothing,
        );
        expect(find.text('Kết thúc ca'), findsNothing);
        final notes = tester.getCenter(find.text('Ghi chú'));
        final lookup = tester.getCenter(find.text('Tra dược thư'));
        expect(notes.dx, greaterThan(lookup.dx));
        expect(lookup.dy, closeTo(notes.dy, 1));
        expect(
          tester
              .getCenter(find.byKey(const ValueKey('p19-end-consultation')))
              .dx,
          greaterThan(
            tester.getCenter(find.byKey(const ValueKey('p19-video-call'))).dx,
          ),
        );
        final voice = tester.getRect(
          find.byKey(const ValueKey('p19-voice-call')),
        );
        final video = tester.getRect(
          find.byKey(const ValueKey('p19-video-call')),
        );
        final exit = tester.getRect(
          find.byKey(const ValueKey('p19-end-consultation')),
        );
        // Ba nút tròn cùng cỡ (so có sai số: phép tính bố cục lệch vài phần triệu pixel).
        for (final r in [exit, video]) {
          expect(r.width, closeTo(voice.width, .01));
          expect(r.height, closeTo(voice.height, .01));
        }
        expect(video.left - voice.right, closeTo(6, .1));
        expect(exit.left - video.right, closeTo(6, .1));

      await tester.enterText(find.byKey(const ValueKey('consultation-message-input')), 'Chị uống sau ăn nhé');
      await _settle(tester);
      await tester.tap(find.byKey(const ValueKey('consultation-message-send')));
      await _settle(tester);
      expect(repo.sends.single.$1, f.session);
      expect(repo.sends.single.$3, 'Chị uống sau ăn nhé');
      expect(find.text('Chị uống sau ăn nhé'), findsOneWidget);
      // Ô nhập đã trống sau khi máy chủ lưu.
      expect(tester.widget<TextField>(find.byKey(const ValueKey('consultation-message-input'))).controller!.text,
          isEmpty);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('send is disabled for empty/whitespace and updates for typing, clearing and restored text', (tester) async {
      await open(tester, _dest());
      final input = find.byKey(const ValueKey('consultation-message-input'));
      final send = find.byKey(const ValueKey('consultation-message-send'));
      Color? background() =>
          (tester.widget<Container>(find.descendant(of: send, matching: find.byType(Container))).decoration as BoxDecoration).color;
      void disabled() {
        expect(tester.widget<GestureDetector>(send).onTap, isNull);
        expect(background(), pharm.T.n200);
      }

      disabled();
      await tester.tap(send);
      await _settle(tester);
      expect(repo.sends, isEmpty);
      await tester.enterText(input, '   \n ');
      await _settle(tester);
      disabled();
      await tester.enterText(input, 'Reply');
      await _settle(tester);
      expect(tester.widget<GestureDetector>(send).onTap, isNotNull);
      expect(background(), pharm.T.primary);
      await tester.enterText(input, '');
      await _settle(tester);
      disabled();
      // Restored drafts update presentation even without TextField.onChanged.
      tester.widget<TextField>(input).controller!.text = 'Restored reply';
      await _settle(tester);
      expect(tester.widget<GestureDetector>(send).onTap, isNotNull);
      await tester.tap(send);
      await _settle(tester);
      expect(repo.sends.single.$3, 'Restored reply');
      disabled();
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('typed reply can still queue while the previous send is in flight', (tester) async {
      await open(tester, _dest());
      repo.heldSend = Completer<void>();
      final input = find.byKey(const ValueKey('consultation-message-input'));
      final send = find.byKey(const ValueKey('consultation-message-send'));
      await tester.enterText(input, 'First reply');
      await _settle(tester);
      await tester.tap(send);
      await _settle(tester);
      expect(repo.sends.length, 1);
      expect(tester.widget<GestureDetector>(send).onTap, isNull);
      await tester.enterText(input, 'Second reply');
      await _settle(tester);
      expect(tester.widget<GestureDetector>(send).onTap, isNotNull);
      await tester.tap(send);
      await _settle(tester);
      repo.heldSend!.complete();
      await _settle(tester);
      expect(repo.sends.map((s) => s.$3), ['First reply', 'Second reply']);
      expect(tester.widget<GestureDetector>(send).onTap, isNull);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('a String session id (p17, CONSULT_ENDED) opens the same chat', (tester) async {
      await open(tester, f.session);
      expect(find.text('Chào dược sĩ'), findsOneWidget);
      expect(repo.reads, isNotEmpty);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('a STATE push to COMPLETED makes it read-only; other sessions/roles are ignored', (tester) async {
      await open(tester, _dest());
      final reads = repo.reads.length;
      repo.value = f.detail(ConsultationStatus.completed);
      pushes.add(ConsultationPush('CONSULTATION_STATE', f.event, f.event, ConsultationRole.pharmacist));
      pushes.add(ConsultationPush('CONSULTATION_STATE', f.session, f.event, ConsultationRole.patient));
      await _settle(tester);
      expect(repo.reads.length, reads);
      expect(find.byKey(const ValueKey('consultation-message-input')), findsOneWidget);

      pushes.add(ConsultationPush('CONSULTATION_STATE', f.session, f.event, ConsultationRole.pharmacist));
      await _settle(tester);
      expect(find.byKey(const ValueKey('consultation-message-input')), findsNothing);
      expect(find.byKey(const ValueKey('consultation-ended-panel')), findsOneWidget);
      expect(find.byKey(const ValueKey('consultation-home')), findsOneWidget);
      expect(find.text('Kết thúc ca'), findsNothing);
      expect(find.text('Chào dược sĩ'), findsOneWidget); // lịch sử vẫn đọc được
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('ending the session from p19 refreshes the chat into COMPLETED, read-only', (tester) async {
      await open(tester, _dest());
      await tester.tap(find.byKey(const ValueKey('p19-end-consultation')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Kết thúc'));
      await tester.pump();
      await _settle(tester);
      await tester.pump(const Duration(seconds: 1));
      expect(ends, 1);
      expect(find.byKey(const ValueKey('consultation-message-input')), findsNothing);
      expect(find.byKey(const ValueKey('consultation-ended-panel')), findsOneWidget);
      expect(find.byKey(const ValueKey('consultation-home')), findsOneWidget);
      await tester.pump(const Duration(seconds: 5)); // snackbar
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('polls every 5 s only while visible; covered or backgrounded stops it', (tester) async {
      final key = await open(tester, _dest());
      final start = repo.reads.length;
      await tester.pump(const Duration(seconds: 5));
      await _settle(tester);
      expect(repo.reads.length, greaterThan(start));

      key.currentState!.pushNamed('p20');
      await tester.pumpAndSettle();
      final covered = repo.reads.length;
      await tester.pump(const Duration(seconds: 15));
      expect(repo.reads.length, covered);

      key.currentState!.pop(); // lộ lại: tải ngay
      await tester.pumpAndSettle();
      expect(repo.reads.length, greaterThan(covered));

      for (final state in const [AppLifecycleState.inactive, AppLifecycleState.hidden, AppLifecycleState.paused]) {
        tester.binding.handleAppLifecycleStateChanged(state);
      }
      await tester.pump();
      final paused = repo.reads.length;
      await tester.pump(const Duration(seconds: 15));
      expect(repo.reads.length, paused);
      for (final state in const [AppLifecycleState.hidden, AppLifecycleState.inactive, AppLifecycleState.resumed]) {
        tester.binding.handleAppLifecycleStateChanged(state);
      }
      await _settle(tester);
      expect(repo.reads.length, greaterThan(paused));
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('no signed-in account: the expired-session message, not an endless spinner', (tester) async {
      repo.accountId = null;
      await open(tester, _dest());
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.text(const ConsultationFailure(401, 0).message), findsOneWidget);
      expect(repo.reads, isEmpty);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('a patient destination is refused and fetches nothing', (tester) async {
      await open(
          tester,
          ConsultationDestination(
              ConsultationRole.patient, ConsultationDestinationKind.chat, f.detail(ConsultationStatus.active)));
      expect(find.text('Không có quyền mở cuộc tư vấn này.'), findsOneWidget);
      expect(repo.reads, isEmpty);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('history (ended) session: patient tabs are grey and disabled, no "Tra dược thư"', (tester) async {
      repo.value = f.detail(ConsultationStatus.completed);
      await open(tester, _dest(ConsultationStatus.completed));
      for (final to in ['p20', 'p21']) {
        final tab = find.byKey(ValueKey('p19-shortcut-$to'));
        expect(tester.widget<InkWell>(tab).onTap, isNull);
        expect(
          find.ancestor(of: tab, matching: find.byWidgetPredicate((w) => w is Material && w.color == pharm.T.n200)),
          findsOneWidget,
        );
      }
      expect(find.text('Tra dược thư'), findsNothing);
      expect(find.byKey(const ValueKey('p19-shortcut-p24')), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });
  });
}
