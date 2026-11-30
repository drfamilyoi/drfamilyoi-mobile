// Cuộc gọi thoại/video (DFOI-56/256): máy trạng thái và điều hướng, không SDK (ZegoCloud không chạy
// trong flutter test) — engine và máy chủ đều là bản giả.
import 'dart:async';

import 'package:drfamilyoi_mobile_pharmacist/features/auth/push_notification_service.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/call/call_controller.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/call/call_engine.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/call/call_models.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/call/call_screens.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/call/call_tones.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/consultation_api.dart';
import 'package:drfamilyoi_mobile_pharmacist/mode_switch.dart' show pharmacistNavigator;
import 'package:drfamilyoi_mobile_pharmacist/pharmacist/screens/consult_room.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';

CallInfo _info(String callId, {String type = 'VOICE'}) => CallInfo(
    callId: callId, sessionId: 's1', type: type, roomId: callId, appId: 1, userId: 'u1', token: 'tok');

class _Backend implements CallBackend {
  Object? startError, joinError;
  final started = <String>[], joined = <String>[], ended = <String>[];

  @override
  Future<CallInfo> startCall(String sessionId, String type) async {
    started.add('$sessionId:$type');
    if (startError != null) throw startError!;
    return _info('c1', type: type);
  }

  @override
  Future<CallInfo> joinCall(String callId) async {
    joined.add(callId);
    if (joinError != null) throw joinError!;
    return _info(callId);
  }

  @override
  Future<void> endCall(String callId) async => ended.add(callId);
}

/// Máy chủ trả cuộc gọi mới, nhưng trong lúc chờ người dùng đã nghe một cuộc gọi đến.
class _BusyAfterStart extends _Backend {
  void closeOther(String _) {}

  @override
  Future<CallInfo> startCall(String sessionId, String type) async {
    final info = await super.startCall(sessionId, type);
    CallRegistry.register('other', closeOther);
    return info;
  }
}

class _Engine implements CallEngine {
  bool joinResult = true;
  CallEngineEvents? events;
  int leaves = 0;
  final mic = <bool>[];
  final speaker = <bool>[];
  bool? joinSpeaker;
  bool speakerThrows = false;
  Completer<void>? joinGate;

  @override
  Future<bool> join(CallInfo info,
      {required bool video, required bool speaker, required CallEngineEvents events}) async {
    this.events = events;
    joinSpeaker = speaker;
    await joinGate?.future;
    return joinResult;
  }

  @override
  Future<void> setSpeaker(bool on) async {
    speaker.add(on);
    if (speakerThrows) throw StateError('native');
  }

  @override
  Future<void> setMic(bool on) async => mic.add(on);
  @override
  Future<void> setCamera(bool on) async {}
  @override
  Future<void> voiceOnly() async {}
  @override
  Future<void> leave() async => leaves++;
  @override
  Widget? get localView => null;
  @override
  Widget? get remoteView => null;
}

/// Một nút mở [screen] lên trên, để thấy màn tự đóng.
Future<void> _open(WidgetTester tester, Widget screen) async {
  await tester.pumpWidget(MaterialApp(
    home: Builder(
      builder: (context) => Scaffold(
        body: TextButton(
          onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => screen)),
          child: const Text('open'),
        ),
      ),
    ),
  ));
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
}

/// Màn cuộc gọi với đồng hồ giả: [advance] đẩy cả đồng hồ của màn lẫn thời gian giả của test, từng giây.
class _Clocked {
  final WidgetTester tester;
  final backend = _Backend(), engine = _Engine();
  var shift = Duration.zero;
  _Clocked(this.tester);

  String status() => tester.widget<Text>(find.byKey(const ValueKey('call-status'))).data!;

  Future<void> advance(int seconds) async {
    for (var i = 0; i < seconds; i++) {
      shift += const Duration(seconds: 1);
      await tester.pump(const Duration(seconds: 1));
    }
  }
}

void main() {
  GoogleFonts.config.allowRuntimeFetching = false;

  group('bắt đầu cuộc gọi', () {
    testWidgets('403 khi bắt đầu: báo lỗi, không mở màn cuộc gọi', (tester) async {
      final backend = _Backend()..startError = const ConsultationException(403, 'Chỉ gọi được khi phiên tư vấn đang diễn ra.');
      CallLaunch? opened;
      await tester.pumpWidget(MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => placeCall(context,
                  backend: backend,
                  sessionId: 's1',
                  video: true,
                  peerName: 'DS Mai',
                  permissions: (_) async => true,
                  open: (l) => opened = l),
              child: const Text('call'),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('call'));
      await tester.pump();
      expect(opened, isNull);
      expect(backend.started, ['s1:VIDEO']);
      expect(find.text('Chỉ gọi được khi phiên tư vấn đang diễn ra.'), findsOneWidget);
    });

    testWidgets('từ chối quyền micro: không gọi máy chủ, không mở màn', (tester) async {
      final backend = _Backend();
      CallLaunch? opened;
      await tester.pumpWidget(MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => placeCall(context,
                  backend: backend,
                  sessionId: 's1',
                  video: false,
                  peerName: 'DS Mai',
                  permissions: (_) async => false,
                  open: (l) => opened = l),
              child: const Text('call'),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('call'));
      await tester.pump();
      expect(opened, isNull);
      expect(backend.started, isEmpty);
      expect(find.text(callPermissionMessage), findsOneWidget);
    });

    testWidgets('trong lúc chờ máy chủ đã nghe một cuộc gọi khác: huỷ cuộc vừa tạo, không mở màn', (tester) async {
      final backend = _BusyAfterStart();
      CallLaunch? opened;
      await tester.pumpWidget(MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => placeCall(context,
                  backend: backend,
                  sessionId: 's1',
                  video: false,
                  peerName: 'DS Mai',
                  permissions: (_) async => true,
                  open: (l) => opened = l),
              child: const Text('call'),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('call'));
      await tester.pump();
      expect(opened, isNull);
      expect(backend.started, ['s1:VOICE']);
      expect(backend.ended, ['c1']);
      expect(CallRegistry.isOpen('other'), isTrue); // cuộc đang nghe không bị đụng tới
      CallRegistry.unregister('other', backend.closeOther);
    });

    test('engine tạo/huỷ lần lượt: bước sau chờ teardown của cuộc trước, kể cả khi nó lỗi', () async {
      final order = <String>[];
      final teardown = Completer<void>();
      final leave = ZegoCallEngine.serial(() async {
        order.add('leave');
        await teardown.future;
        order.add('destroyed');
        throw StateError('native');
      });
      final join = ZegoCallEngine.serial(() async => order.add('create'));
      await Future<void>.delayed(Duration.zero);
      expect(order, ['leave']);
      teardown.complete();
      await join;
      await expectLater(leave, throwsStateError);
      expect(order, ['leave', 'destroyed', 'create']);
    });

    test('lỗi của máy chủ thành câu tiếng Việt theo mã', () async {
      Future<String> startWith(int status, String body) async {
        final api = ConsultationApi(
            baseUrl: 'https://be.test',
            accessToken: () => 'tok',
            client: MockClient((_) async => http.Response(body, status)));
        try {
          await api.startCall('s1', 'VOICE');
          return 'ok';
        } on ConsultationException catch (e) {
          return e.message;
        }
      }

      expect(await startWith(409, '{"error":"a call is already in progress"}'),
          'Phiên này đang có một cuộc gọi khác. Thử lại sau ít phút.');
      expect(await startWith(503, '{"error":"calls not available"}'),
          'Máy chủ chưa bật tính năng gọi. Không thể kết nối cuộc gọi. Vui lòng thử lại sau.');
      expect(await startWith(500, ''), 'Không thể kết nối cuộc gọi. Vui lòng thử lại sau.');
    });
  });

  group('màn cuộc gọi', () {
    testWidgets('quá 45 giây bên kia chưa vào: CONS_013, gọi /end, đóng màn', (tester) async {
      final backend = _Backend(), engine = _Engine();
      await _open(tester, CallScreen(launch: CallLaunch(_info('c1'), 'DS Mai'), backend: backend, engine: engine));
      expect(find.text('Đang gọi…'), findsOneWidget);
      await tester.pump(const Duration(seconds: 44));
      expect(find.byType(CallScreen), findsOneWidget);
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(find.byType(CallScreen), findsNothing);
      expect(find.text(callFailedMessage), findsOneWidget);
      expect(backend.ended, ['c1']);
      expect(engine.leaves, 1);
    });

    testWidgets('vào phòng thất bại: CONS_013 ngay', (tester) async {
      final backend = _Backend(), engine = _Engine()..joinResult = false;
      await _open(tester, CallScreen(launch: CallLaunch(_info('c1'), 'DS Mai'), backend: backend, engine: engine));
      expect(find.byType(CallScreen), findsNothing);
      expect(find.text(callFailedMessage), findsOneWidget);
      expect(backend.ended, ['c1']);
    });

    testWidgets('gác máy gọi /end đúng một lần', (tester) async {
      final backend = _Backend(), engine = _Engine();
      await _open(tester, CallScreen(launch: CallLaunch(_info('c1'), 'DS Mai'), backend: backend, engine: engine));
      engine.events!.remoteJoined();
      await tester.pump();
      // DFOI-418: a paid session (no planLog) counts down from 5 minutes; no count-up, never 'Đã kết nối'.
      String status() => tester.widget<Text>(find.byKey(const ValueKey('call-status'))).data!;
      expect(status(), matches(RegExp(r'^Còn 0[45]:\d\d$')));
      expect(find.textContaining(RegExp(r'^\d\d:\d\d$')), findsNothing);
      expect(find.text('Đã kết nối'), findsNothing);
      await tester.pump(const Duration(seconds: 3));
      expect(status(), matches(RegExp(r'^Còn 0[45]:\d\d$')));
      expect(find.textContaining(RegExp(r'^\d\d:\d\d$')), findsNothing);
      expect(find.text('Đã kết nối'), findsNothing);
      await tester.tap(find.byKey(const ValueKey('call-hang-up')));
      await tester.pumpAndSettle();
      expect(find.byType(CallScreen), findsNothing);
      expect(backend.ended, ['c1']);
      expect(engine.leaves, 1);
      // Hết 45 giây sau khi đã gác máy: không có /end thứ hai.
      await tester.pump(const Duration(seconds: 60));
      expect(backend.ended, ['c1']);
    });

    testWidgets('paid call: warning in the last 90 s without Gia hạn, hangs up at 5:00', (tester) async {
      final backend = _Backend(), engine = _Engine();
      // connectedAt is the real clock; the screen's clock runs ahead by the fake time pumped so far.
      var shift = Duration.zero;
      await _open(
          tester,
          CallScreen(
            launch: CallLaunch(_info('c1'), 'DS Mai'),
            backend: backend,
            engine: engine,
            now: () => DateTime.now().add(shift),
          ));
      engine.events!.remoteJoined();
      await tester.pump();
      Future<void> advance(int seconds) async {
        for (var i = 0; i < seconds; i++) {
          shift += const Duration(seconds: 1);
          await tester.pump(const Duration(seconds: 1));
        }
      }

      final warning = find.byKey(const ValueKey('call-plan-warning'));
      await advance(200); // 1:40 left
      expect(warning, findsNothing);
      await advance(20); // 1:20 left
      expect(warning, findsOneWidget);
      expect(find.byKey(const ValueKey('call-plan-extend')), findsNothing);
      await advance(70); // 0:10 left
      expect(find.byType(CallScreen), findsOneWidget);
      expect(backend.ended, isEmpty);
      await advance(15);
      await tester.pumpAndSettle();
      expect(find.byType(CallScreen), findsNothing);
      expect(backend.ended, ['c1']);
      expect(engine.leaves, 1);
    });

    // DFOI-418 review: the paid 5-minute limit applies only once the call log confirms there is no allowance.
    Future<_Clocked> openClocked(WidgetTester tester, Future<CallLog> Function() planLog) async {
      final c = _Clocked(tester);
      await _open(
          tester,
          CallScreen(
            launch: CallLaunch(_info('c1'), 'DS Mai'),
            backend: c.backend,
            engine: c.engine,
            planLog: planLog,
            now: () => DateTime.now().add(c.shift),
          ));
      c.engine.events!.remoteJoined();
      await tester.pump();
      return c;
    }

    testWidgets('plan call: failed first read retries after 15 s and keeps the 10-minute allowance', (tester) async {
      var reads = 0;
      final c = await openClocked(tester, () async {
        reads++;
        if (reads == 1) throw Exception('call log unavailable');
        return CallLog.fromJson({'calls': [], 'plan': {'source': 'GROUP_QUOTA', 'callMinutes': 10,
            'units': 1, 'limitSeconds': 600, 'usedSeconds': 0, 'canExtend': false}});
      });
      expect(reads, 1);
      expect(c.status(), 'Đã kết nối'); // read failed: no guess
      await c.advance(10);
      expect(reads, 1);
      expect(c.status(), 'Đã kết nối');
      await c.advance(6); // 16 s after the failed attempt
      expect(reads, 2);
      expect(c.status(), matches(RegExp(r'^Còn (09:\d\d|10:00)$')));
      await c.advance(285); // 301 s in total
      expect(find.byType(CallScreen), findsOneWidget);
      expect(c.backend.ended, isEmpty);
      expect(c.status(), startsWith('Còn '));
      expect(c.status(), matches(RegExp(r'^Còn (0[5-9]:\d\d|10:00)$')));
      await tester.tap(find.byKey(const ValueKey('call-hang-up')));
      await tester.pumpAndSettle();
    });

    testWidgets('plan call: call log never answers → no countdown, no warning, no hang-up', (tester) async {
      var reads = 0;
      final c = await openClocked(tester, () async {
        reads++;
        throw Exception('call log unavailable');
      });
      await c.advance(360);
      expect(find.byType(CallScreen), findsOneWidget);
      expect(c.backend.ended, isEmpty);
      expect(c.status(), 'Đã kết nối');
      expect(find.byKey(const ValueKey('call-plan-warning')), findsNothing);
      expect(reads, greaterThan(1)); // keeps retrying
      await tester.tap(find.byKey(const ValueKey('call-hang-up')));
      await tester.pumpAndSettle();
    });

    testWidgets('paid call (call log without plan): counts down from 5:00, hangs up, reads once', (tester) async {
      var reads = 0;
      final c = await openClocked(tester, () async {
        reads++;
        return CallLog.fromJson({'calls': [], 'plan': null});
      });
      await tester.pump();
      expect(c.status(), matches(RegExp(r'^Còn 0[45]:\d\d$')));
      await c.advance(290);
      expect(find.byType(CallScreen), findsOneWidget);
      expect(c.backend.ended, isEmpty);
      expect(c.status(), matches(RegExp(r'^Còn 00:\d\d$')));
      expect(find.byKey(const ValueKey('call-plan-warning')), findsOneWidget);
      await c.advance(15);
      await tester.pumpAndSettle();
      expect(find.byType(CallScreen), findsNothing);
      expect(c.backend.ended, ['c1']);
      expect(reads, 1); // known paid: no periodic re-reads, no re-read at time-up
    });

    testWidgets('CALL_ENDED đóng màn đang gọi', (tester) async {
      final backend = _Backend(), engine = _Engine();
      await _open(tester, CallScreen(launch: CallLaunch(_info('c1'), 'DS Mai'), backend: backend, engine: engine));
      expect(CallRegistry.isOpen('c1'), isTrue);
      CallRegistry.close('c1');
      await tester.pumpAndSettle();
      expect(find.byType(CallScreen), findsNothing);
      expect(find.text(callOverMessage), findsOneWidget);
      expect(backend.ended, ['c1']);
      expect(CallRegistry.busy, isFalse);
    });

    testWidgets('plan call shows the countdown and Gia hạn in the last minute', (tester) async {
      final backend = _Backend(), engine = _Engine();
      await _open(
          tester,
          CallScreen(
            launch: CallLaunch(_info('c1'), 'DS Mai'),
            backend: backend,
            engine: engine,
            planLog: () async => CallLog.fromJson({'calls': [], 'plan': {'source': 'GROUP_QUOTA', 'callMinutes': 5,
                'units': 1, 'limitSeconds': 300, 'usedSeconds': 250, 'canExtend': true}}),
            extendPlan: () async => CallLog.fromJson({'calls': [], 'plan': {'source': 'GROUP_QUOTA', 'callMinutes': 5,
                'units': 2, 'limitSeconds': 600, 'usedSeconds': 251, 'canExtend': false}}),
          ));
      engine.events!.remoteJoined();
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      // DFOI-418: the countdown is the status line; no second timer line.
      // planRemainingSeconds uses the real clock, so 50 or 49 depending on the second boundary.
      final status = tester.widget<Text>(find.byKey(const ValueKey('call-status'))).data!;
      expect(status, matches(RegExp(r'^Còn 00:(49|50)$')));
      expect(find.byKey(const ValueKey('call-plan-remaining')), findsNothing);
      expect(find.textContaining(RegExp(r'^\d\d:\d\d$')), findsNothing);
      expect(find.byKey(const ValueKey('call-plan-warning')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('call-plan-extend')));
      await tester.pump();
      expect(find.byKey(const ValueKey('call-plan-warning')), findsNothing);
      await tester.tap(find.byKey(const ValueKey('call-hang-up')));
      await tester.pumpAndSettle();
    });

    testWidgets('plan call: hết giờ thì đọc lại một lần rồi gác máy', (tester) async {
      final backend = _Backend(), engine = _Engine();
      var reads = 0;
      await _open(
          tester,
          CallScreen(
            launch: CallLaunch(_info('c1'), 'DS Mai'),
            backend: backend,
            engine: engine,
            planLog: () async {
              reads++;
              return CallLog.fromJson({'calls': [], 'plan': {'source': 'TRIAL', 'callMinutes': 5,
                  'units': 1, 'limitSeconds': 300, 'usedSeconds': 300, 'canExtend': false}});
            },
          ));
      engine.events!.remoteJoined();
      await tester.pump();
      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();
      expect(find.byType(CallScreen), findsNothing);
      expect(backend.ended, ['c1']);
      expect(reads, 2); // lần vào cuộc + một lần khi hết giờ
    });

    testWidgets('mạng yếu: dải CONS_014, hết khi mạng hồi; tắt micro không rơi cuộc gọi', (tester) async {
      final backend = _Backend(), engine = _Engine();
      await _open(tester, CallScreen(launch: CallLaunch(_info('c1'), 'DS Mai'), backend: backend, engine: engine));
      engine.events!.remoteJoined();
      engine.events!.quality('u2', true);
      await tester.pump();
      expect(find.text(weakNetworkMessage), findsOneWidget);
      engine.events!.quality('u2', false);
      await tester.pump();
      expect(find.text(weakNetworkMessage), findsNothing);
      await tester.tap(find.byKey(const ValueKey('call-mic')));
      await tester.pump();
      expect(engine.mic, [false]);
      expect(find.byType(CallScreen), findsOneWidget);
      expect(backend.ended, isEmpty);
      await tester.tap(find.byKey(const ValueKey('call-hang-up')));
      await tester.pumpAndSettle();
    });
  });

  group('loa ngoài (DFOI-317)', () {
    CallController make(_Engine e, {String type = 'VOICE'}) =>
        CallController(launch: CallLaunch(_info('c1', type: type), 'DS Mai'), backend: _Backend(), engine: e);

    test('thoại vào bằng loa trong', () async {
      final e = _Engine(), c = make(e);
      await c.start();
      expect(e.joinSpeaker, false);
      expect(c.speakerOn, false);
      c.hangUp();
    });

    test('video vào bằng loa ngoài', () async {
      final e = _Engine(), c = make(e, type: 'VIDEO');
      await c.start();
      expect(e.joinSpeaker, true);
      expect(c.speakerOn, true);
      c.hangUp();
    });

    test('bấm trước khi vào phòng xong thì áp dụng ngay sau khi vào', () async {
      final e = _Engine()..joinGate = Completer<void>();
      final c = make(e);
      final started = c.start();
      await Future<void>.delayed(Duration.zero);
      await c.toggleSpeaker();
      final before = e.speaker.length;
      e.joinGate!.complete();
      await started;
      expect(e.speaker.length, before + 1); // áp lại sau khi vào phòng
      expect(e.speaker.last, true);
      c.hangUp();
    });

    test('lựa chọn sống sót qua micro, camera và chỉ thoại', () async {
      final e = _Engine(), c = make(e, type: 'VIDEO');
      await c.start();
      await c.toggleSpeaker();
      expect(c.speakerOn, false);
      await c.toggleMic();
      await c.toggleCamera();
      final n = e.speaker.length;
      await c.switchToVoice();
      expect(e.speaker.length, n + 1);
      expect(c.speakerOn, false);
      expect(e.speaker.last, false);
      c.hangUp();
    });

    test('sau khi kết thúc bấm không làm gì', () async {
      final e = _Engine(), c = make(e);
      await c.start();
      c.hangUp();
      final n = e.speaker.length;
      await c.toggleSpeaker();
      expect(e.speaker.length, n);
      expect(c.speakerOn, false);
    });

    test('engine lỗi không làm rơi cuộc gọi', () async {
      final e = _Engine(), c = make(e);
      await c.start();
      e.speakerThrows = true;
      await c.toggleSpeaker();
      expect(c.phase, isNot(CallPhase.ended));
      c.hangUp();
    });
  });

  group('nút loa ngoài (DFOI-317)', () {
    final speakerBtn = find.byKey(const ValueKey('call-speaker'));

    testWidgets('hiện lúc đổ chuông và khi đang gọi (thoại)', (tester) async {
      final engine = _Engine();
      await _open(tester, CallScreen(launch: CallLaunch(_info('c1'), 'DS Mai'), backend: _Backend(), engine: engine));
      expect(speakerBtn, findsOneWidget);
      expect(find.byTooltip('Bật loa ngoài'), findsOneWidget);
      engine.events!.remoteJoined();
      await tester.pump();
      expect(speakerBtn, findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('call-hang-up')));
      await tester.pumpAndSettle();
    });

    testWidgets('video bắt đầu bằng loa ngoài', (tester) async {
      await _open(tester,
          CallScreen(launch: CallLaunch(_info('c1', type: 'VIDEO'), 'DS Mai'), backend: _Backend(), engine: _Engine()));
      expect(find.byTooltip('Tắt loa ngoài'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('call-hang-up')));
      await tester.pumpAndSettle();
    });

    testWidgets('bấm đổi nhãn và engine', (tester) async {
      final engine = _Engine();
      await _open(tester, CallScreen(launch: CallLaunch(_info('c1'), 'DS Mai'), backend: _Backend(), engine: engine));
      await tester.tap(speakerBtn);
      await tester.pump();
      expect(find.byTooltip('Tắt loa ngoài'), findsOneWidget);
      expect(engine.speaker.last, true);
      await tester.tap(speakerBtn);
      await tester.pump();
      expect(find.byTooltip('Bật loa ngoài'), findsOneWidget);
      expect(engine.speaker.last, false);
      await tester.tap(find.byKey(const ValueKey('call-hang-up')));
      await tester.pumpAndSettle();
    });

    testWidgets('kiểu dược sĩ vẽ được nút', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        onGenerateRoute: (s) => MaterialPageRoute<void>(
            builder: (_) => P22VideoCall(backend: _Backend(), engine: _Engine()),
            settings: RouteSettings(name: s.name, arguments: CallLaunch(_info('c1'), 'Lan'))),
      ));
      await tester.pump();
      expect(speakerBtn, findsOneWidget);
      expect(tester.takeException(), isNull);
      CallRegistry.close('c1');
      await tester.pumpAndSettle();
    });
  });

  group('cuộc gọi đến', () {
    testWidgets('từ chối gọi /end và đóng màn', (tester) async {
      final backend = _Backend();
      await _open(
          tester,
          IncomingCallScreen(
              call: const IncomingCall('c9', 's1', 'VIDEO', 'Nguyễn Thị Lan'),
              backend: backend,
              openCall: (_, _) => fail('không được mở cuộc gọi')));
      expect(find.text('Nguyễn Thị Lan'), findsOneWidget);
      expect(find.text('Cuộc gọi video đến'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('call-decline')));
      await tester.pumpAndSettle();
      expect(find.byType(IncomingCallScreen), findsNothing);
      expect(backend.ended, ['c9']);
      expect(backend.joined, isEmpty);
    });

    testWidgets('nghe máy gọi /join và mở cuộc gọi bằng token đó, không /end', (tester) async {
      final backend = _Backend();
      CallLaunch? launch;
      await _open(
          tester,
          IncomingCallScreen(
              call: const IncomingCall('c9', 's1', 'VOICE', 'Nguyễn Thị Lan'),
              backend: backend,
              permissions: (_) async => true,
              openCall: (context, l) {
                launch = l;
                Navigator.of(context).pop();
              }));
      await tester.tap(find.byKey(const ValueKey('call-accept')));
      await tester.pumpAndSettle();
      expect(backend.joined, ['c9']);
      expect(launch?.info.token, 'tok');
      expect(launch?.outgoing, isFalse);
      expect(launch?.peerName, 'Nguyễn Thị Lan');
      expect(backend.ended, isEmpty);
    });

    testWidgets('nghe máy khi cuộc gọi đã xong (409): báo và đóng', (tester) async {
      final backend = _Backend()..joinError = const ConsultationException(409, callOverMessage);
      await _open(
          tester,
          IncomingCallScreen(
              call: const IncomingCall('c9', 's1', 'VOICE', 'Lan'),
              backend: backend,
              permissions: (_) async => true,
              openCall: (_, _) => fail('không được mở cuộc gọi')));
      await tester.tap(find.byKey(const ValueKey('call-accept')));
      await tester.pumpAndSettle();
      expect(find.byType(IncomingCallScreen), findsNothing);
      expect(find.text(callOverMessage), findsOneWidget);
    });

    testWidgets('DFOI-362: máy khác đã nghe (409 hoặc CALL_ANSWERED): báo đúng câu và đóng', (tester) async {
      final backend = _Backend()..joinError = const ConsultationException(409, answeredElsewhereMessage);
      await _open(
          tester,
          IncomingCallScreen(
              call: const IncomingCall('c9', 's1', 'VOICE', 'Lan'),
              backend: backend,
              permissions: (_) async => true,
              openCall: (_, _) => fail('không được mở cuộc gọi')));
      await tester.tap(find.byKey(const ValueKey('call-accept')));
      await tester.pumpAndSettle();
      expect(find.text(answeredElsewhereMessage), findsOneWidget);

      await _open(
          tester,
          IncomingCallScreen(
              call: const IncomingCall('c8', 's1', 'VOICE', 'Lan'), backend: _Backend(), openCall: (_, _) {}));
      CallRegistry.close('c8', answeredElsewhereMessage);
      await tester.pumpAndSettle();
      expect(find.byType(IncomingCallScreen), findsNothing);
      expect(find.text(answeredElsewhereMessage), findsWidgets);
    });

    testWidgets('CALL_ENDED đóng màn đang đổ chuông', (tester) async {
      final backend = _Backend();
      await _open(
          tester,
          IncomingCallScreen(
              call: const IncomingCall('c9', 's1', 'VOICE', 'Lan'), backend: backend, openCall: (_, _) {}));
      CallRegistry.close('c9');
      await tester.pumpAndSettle();
      expect(find.byType(IncomingCallScreen), findsNothing);
      expect(backend.ended, ['c9']);
    });
  });

  group('push INCOMING_CALL', () {
    test('payload giữ đủ cuộc gọi, kể cả tên có dấu hai chấm', () {
      final payload = serverPushPayload({
        'type': incomingCallPush,
        'callId': 'c9',
        'sessionId': 's1',
        'callType': 'VIDEO',
        'callerName': 'DS: Hoàng Mai',
      });
      expect(isServerPushPayload(payload), isTrue);
      final call = IncomingCall.fromPayload(payload)!;
      expect([call.callId, call.sessionId, call.callType, call.callerName], ['c9', 's1', 'VIDEO', 'DS: Hoàng Mai']);
      expect(isServerPushPayload(callEndedPush), isFalse); // không bao giờ hiện thông báo
    });

    test('dược sĩ mở ở navigator dược sĩ, bệnh nhân ở navigator gốc, chưa sẵn sàng thì chờ', () {
      expect(incomingCallTarget(pharmacistOpen: true, userOpen: false), CallTarget.pharmacist);
      expect(incomingCallTarget(pharmacistOpen: true, userOpen: true), CallTarget.pharmacist);
      expect(incomingCallTarget(pharmacistOpen: false, userOpen: true), CallTarget.patient);
      expect(incomingCallTarget(pharmacistOpen: false, userOpen: false), CallTarget.notYet);
    });

    testWidgets('bấm thông báo của dược sĩ mở p22 với cuộc gọi đến', (tester) async {
      final key = GlobalKey<NavigatorState>();
      final opened = <RouteSettings>[];
      await tester.pumpWidget(MaterialApp(
        navigatorKey: key,
        onGenerateRoute: (s) {
          opened.add(s);
          return MaterialPageRoute<void>(builder: (_) => Text('${s.name}'), settings: s);
        },
      ));
      pharmacistNavigator = key;
      addTearDown(() => pharmacistNavigator = null);
      final payload = serverPushPayload(
          {'type': incomingCallPush, 'callId': 'c9', 'sessionId': 's1', 'callType': 'VOICE', 'callerName': 'Lan'});
      expect(openServerPush(payload), isTrue);
      await tester.pumpAndSettle();
      expect(opened.last.name, 'p22');
      expect((opened.last.arguments as IncomingCall).callId, 'c9');
    });
  });

  group('p22', () {
    Future<Object?> pumpP22(WidgetTester tester, Object? args, {_Backend? backend, _Engine? engine}) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      Object? p20;
      await tester.pumpWidget(MaterialApp(
        onGenerateRoute: (s) => MaterialPageRoute<void>(
            builder: (_) => s.name == 'p20' ? const Text('p20-opened') : P22VideoCall(backend: backend, engine: engine),
            settings: RouteSettings(name: s.name, arguments: s.name == 'p20' ? (p20 = s.arguments) : args)),
      ));
      await tester.pump();
      await tester.tap(find.byWidgetPredicate((w) => w is PhosphorIcon && w.icon == PhosphorIconsDuotone.firstAidKit));
      await tester.pumpAndSettle();
      expect(find.text('p20-opened'), findsOneWidget);
      return p20;
    }

    testWidgets('đang gọi: hồ sơ bệnh nhân mở p20 của đúng phiên, cuộc gọi vẫn giữ', (tester) async {
      final backend = _Backend(), engine = _Engine();
      expect(await pumpP22(tester, CallLaunch(_info('c1'), 'Lan'), backend: backend, engine: engine), 's1');
      expect(backend.ended, isEmpty);
      CallRegistry.close('c1'); // dọn: cuộc gọi đóng dù p22 không ở trên cùng
      await tester.pumpAndSettle();
      expect(backend.ended, ['c1']);
      expect(find.byType(P22VideoCall), findsNothing);
    });

    testWidgets('không có cuộc gọi: vẫn mở p20 kèm id phiên', (tester) async {
      expect(await pumpP22(tester, 's9'), 's9');
    });

    testWidgets('DFOI-409: đang gọi video vẫn tra dược thư được, quay lại cuộc gọi còn nguyên', (tester) async {
      tester.view.physicalSize = const Size(360, 640); // máy nhỏ: đủ nút của cuộc gọi video
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      final backend = _Backend(), engine = _Engine();
      await tester.pumpWidget(MaterialApp(
        onGenerateRoute: (s) => MaterialPageRoute<void>(
            builder: (context) => s.name == 'p23'
                ? Scaffold(body: TextButton(onPressed: () => Navigator.pop(context), child: const Text('p23-opened')))
                : P22VideoCall(backend: backend, engine: engine),
            settings: RouteSettings(
                name: s.name, arguments: CallLaunch(_info('c1', type: 'VIDEO'), 'Lan'))),
      ));
      await tester.pump();
      expect(tester.takeException(), isNull);
      await tester.tap(find.byTooltip('Tra dược thư'));
      await tester.pumpAndSettle();
      expect(find.text('p23-opened'), findsOneWidget);
      await tester.tap(find.text('p23-opened'));
      await tester.pumpAndSettle();
      expect(find.byType(P22VideoCall), findsOneWidget);
      expect(backend.ended, isEmpty);
      CallRegistry.close('c1');
      await tester.pumpAndSettle();
    });
  });

  group('âm báo (DFOI-303)', () {
    final tones = <String>[];
    setUp(() {
      tones.clear();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(CallTones.channel, (call) async {
        tones.add(call.method);
        return null;
      });
    });
    tearDown(() => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(CallTones.channel, null));

    testWidgets('người gọi nghe tút chờ tới khi bên kia vào, rồi tắt', (tester) async {
      final backend = _Backend(), engine = _Engine();
      await _open(tester, CallScreen(launch: CallLaunch(_info('c1'), 'DS Mai'), backend: backend, engine: engine));
      expect(tones, ['ringback']);
      engine.events!.remoteJoined();
      await tester.pump();
      expect(tones, ['ringback', 'stop']);
      await tester.tap(find.byKey(const ValueKey('call-hang-up')));
      await tester.pumpAndSettle();
      expect(tones.last, 'stop');
    });

    testWidgets('hết 45 giây không ai nghe: tắt tút chờ', (tester) async {
      await _open(tester, CallScreen(launch: CallLaunch(_info('c1'), 'DS Mai'), backend: _Backend(), engine: _Engine()));
      await tester.pump(const Duration(seconds: 45));
      await tester.pumpAndSettle();
      expect(tones, ['ringback', 'stop']);
    });

    testWidgets('bên nghe máy không có tút chờ', (tester) async {
      await _open(tester,
          CallScreen(launch: CallLaunch(_info('c1'), 'DS Mai', outgoing: false), backend: _Backend(), engine: _Engine()));
      expect(tones, isNot(contains('ringback')));
    });

    testWidgets('cuộc gọi đến đổ chuông; từ chối là tắt', (tester) async {
      await _open(tester, IncomingCallScreen(
          call: const IncomingCall('c9', 's1', 'VOICE', 'DS Mai'), openCall: (_, _) {}, backend: _Backend()));
      expect(tones, ['ringtone']);
      await tester.tap(find.byKey(const ValueKey('call-decline')));
      await tester.pumpAndSettle();
      expect(tones, ['ringtone', 'stop']);
    });

    testWidgets('màn cuộc gọi đến bị gỡ khi chưa quyết định: tắt chuông', (tester) async {
      await _open(tester, IncomingCallScreen(
          call: const IncomingCall('c9', 's1', 'VOICE', 'DS Mai'), openCall: (_, _) {}, backend: _Backend()));
      expect(tones, ['ringtone']);
      await tester.pumpWidget(const SizedBox());
      expect(tones, ['ringtone', 'stop']);
    });

    testWidgets('nghe máy là tắt chuông ngay, trước khi mở cuộc gọi', (tester) async {
      late List<String> atOpen;
      await _open(tester, IncomingCallScreen(
          call: const IncomingCall('c9', 's1', 'VOICE', 'DS Mai'),
          openCall: (context, _) {
            atOpen = [...tones];
            Navigator.of(context).pop();
          },
          backend: _Backend(),
          permissions: (_) async => true));
      await tester.tap(find.byKey(const ValueKey('call-accept')));
      await tester.pumpAndSettle();
      expect(atOpen, ['ringtone', 'stop']);
    });

    testWidgets('bên gọi bỏ máy (CALL_ENDED) khi đang đổ chuông: tắt', (tester) async {
      await _open(tester, IncomingCallScreen(
          call: const IncomingCall('c9', 's1', 'VOICE', 'DS Mai'), openCall: (_, _) {}, backend: _Backend()));
      CallRegistry.close('c9');
      await tester.pumpAndSettle();
      expect(tones, ['ringtone', 'stop']);
    });
  });
}
