import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/consultation_api.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/consultation_chat_controller.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/consultation_chat_widgets.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/consultation_models.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/consultation_routing.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/consultation_runtime.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/call/call_models.dart';
import 'package:drfamilyoi_mobile_pharmacist/screens/consultation/consultation_chat_view.dart';
import 'package:drfamilyoi_mobile_pharmacist/prototype/design.dart';
import 'consultation_chat_test.dart' show ChatRepo;
import 'consultation_test.dart' as f;

const topic = 'Tôi muốn hỏi về tương tác thuốc và cách dùng thuốc đúng giờ';
const note = 'Tôi đang dùng thuốc theo đơn. Xin tư vấn cách dùng cùng bữa ăn.';
final today = DateTime(2026, 10, 19, 0, 3);
ConsultationDetail detail({
  ConsultationStatus status = ConsultationStatus.active,
  DateTime? start,
  DateTime? end,
  String id = f.session,
  String? pharmacistAvatarUrl,
}) => ConsultationDetail(
  ConsultationSession(
    id: id,
    patientId: f.patient,
    pharmacistId: f.pharmacist,
    patientName: 'Người thử',
    pharmacistName: 'DS. Nguyễn Hoàng Minh Phương',
    pharmacistAvatarUrl: pharmacistAvatarUrl,
    topic: topic,
    requestNote: note,
    status: status,
    createdAt: today,
    expiresAt: today,
    acceptedAt: start,
    endedAt: end,
  ),
  today,
);
ConsultSession workspace({
  int? rating,
  String id = f.session,
  String patient = f.patient,
  String status = 'COMPLETED',
}) => ConsultSession(
  id: id,
  status: status,
  topic: topic,
  patientId: patient,
  pharmacistId: f.pharmacist,
  patientName: 'Người thử',
  pharmacistName: 'DS. Nguyễn Hoàng Minh Phương',
  rating: rating,
  endedAt: today,
);

class Api extends ConsultationApi {
  ConsultSession value = workspace();
  Object? failure;
  Completer<ConsultSession>? held, heldEnd;
  Completer<CallInfo>? heldCall;
  final reads = <String>[], ends = <String>[], cancelledCalls = <String>[];
  final calls = <(String, String)>[];
  @override
  Future<ConsultSession> session(String id) async {
    reads.add(id);
    if (held != null) return held!.future;
    if (failure != null) throw failure!;
    return value;
  }

  @override
  Future<ConsultSession> end(String id) async {
    ends.add(id);
    if (heldEnd != null) return heldEnd!.future;
    return value;
  }

  @override
  Future<CallInfo> startCall(String id, String type) async {
    calls.add((id, type));
    if (heldCall != null) return heldCall!.future;
    throw const ConsultationException(503, 'Gọi tạm thời chưa khả dụng.');
  }

  @override
  Future<void> endCall(String id, {String? reason}) async {
    cancelledCalls.add(id);
  }
}

ConsultationMessage message(
  String id,
  int seq,
  DateTime at, {
  bool own = false,
  String? text,
}) => ConsultationMessage(
  id: id,
  sessionId: f.session,
  senderId: own ? f.patient : f.pharmacist,
  messageType: 'TEXT',
  content: text ?? 'Tin nhắn $id',
  sequence: '$seq',
  createdAt: at,
);
Widget app(
  Widget child, {
  GlobalKey<NavigatorState>? nav,
  GlobalKey? capture,
  double scale = 1,
  double keyboard = 0,
  void Function(RouteSettings)? routing,
}) => MaterialApp(
  theme: ThemeData(
    textTheme: GoogleFonts.sourceSerif4TextTheme(),
    colorScheme: ColorScheme.fromSeed(
      seedColor: T.green,
      primary: T.green,
      surface: T.ground,
    ),
  ),
  navigatorKey: nav,
  navigatorObservers: [consultationRouteObserver],
  builder: (context, body) => MediaQuery(
    data: MediaQuery.of(context).copyWith(
      textScaler: TextScaler.linear(scale),
      viewInsets: EdgeInsets.only(bottom: keyboard),
    ),
    child: RepaintBoundary(key: capture, child: body!),
  ),
  onGenerateRoute: (s) {
    routing?.call(s);
    return MaterialPageRoute<Object?>(
      settings: s,
      builder: (_) => Scaffold(body: Text('route ${s.name}')),
    );
  },
  home: child,
);
PatientConsultationChatView view(
  ChatRepo r,
  Api api, {
  Stream<String?>? accounts,
  Future<bool> Function(bool)? permissions,
  Key? key,
}) => PatientConsultationChatView(
  key: key,
  destination: ConsultationDestination(
    ConsultationRole.patient,
    ConsultationDestinationKind.chat,
    r.value,
  ),
  repository: r,
  api: api,
  pushes: const Stream.empty(),
  reconnections: const Stream.empty(),
  accounts: accounts ?? const Stream.empty(),
  callPermissions: permissions,
  displayNow: () => today,
);
Finder key(String name) => find.byKey(ValueKey('consultation-$name'));
Future<void> tap(WidgetTester t, Finder finder) async {
  await t.pump();
  await t.ensureVisible(finder);
  await t.tap(finder);
  await t.pump();
  final sending = find.byWidgetPredicate(
    (widget) =>
        widget is ConsultationMessageBubble &&
        widget.own &&
        widget.item.delivery == ConsultationDelivery.sending,
  );
  if (sending.evaluate().isNotEmpty) {
    // The sending clock deliberately never settles while the POST is held.
    for (var i = 0; i < 3; i++) {
      await t.pump(const Duration(milliseconds: 200));
    }
  } else {
    await t.pumpAndSettle();
  }
}

Future<void> menu(WidgetTester t) => tap(t, key('menu'));
Future<void> finish(WidgetTester t) async {
  await menu(t);
  await tap(t, key('end'));
}

void main() {
  testWidgets('incoming message groups show one profile icon', (tester) async {
    GoogleFonts.config.allowRuntimeFetching = false;
    final messages = [
      message('first', 1, today),
      message('second', 2, today),
      message('reply', 3, today, own: true),
      message('third', 4, today),
    ];
    await tester.pumpWidget(app(Scaffold(
      body: ConsultationMessageList(
        items: [
          for (final m in messages)
            ConsultationChatItem(m.id, m.sessionId, m.senderId, m.content,
                delivery: ConsultationDelivery.saved, message: m),
        ],
        accountId: f.patient,
        canRetry: false,
        onRetry: (_) {},
        now: () => today,
      ),
    )));

    expect(find.byIcon(Icons.person_outline), findsNWidgets(2));
    final first = find.byKey(const ValueKey('message-first'));
    final second = find.byKey(const ValueKey('message-second'));
    final reply = find.byKey(const ValueKey('message-reply'));
    expect(tester.getTopLeft(first).dx, tester.getTopLeft(second).dx);
    expect(tester.getTopRight(reply).dx, greaterThan(tester.getTopRight(first).dx));
  });

  testWidgets('incoming pharmacist messages use the session photo', (tester) async {
    GoogleFonts.config.allowRuntimeFetching = false;
    const photo = 'https://example.invalid/pharmacist.png';
    final incoming = message('peer-photo', 1, today);
    await tester.pumpWidget(app(Scaffold(
      body: ConsultationMessageList(
        items: [ConsultationChatItem(incoming.id, incoming.sessionId, incoming.senderId,
          incoming.content, delivery: ConsultationDelivery.saved, message: incoming)],
        accountId: f.patient,
        peerAvatarUrl: photo,
        canRetry: false,
        onRetry: (_) {},
        now: () => today,
      ),
    )));
    expect(tester.widget<Avatar>(find.byType(Avatar)).url, photo);
    expect(find.byType(Image), findsOneWidget);
  });

  testWidgets('request stays left and full width when call history arrives', (tester) async {
    GoogleFonts.config.allowRuntimeFetching = false;
    const request = ValueKey('request-card');
    Future<void> show(List<CallLogEntry> calls) => tester.pumpWidget(MaterialApp(
      home: Scaffold(body: ConsultationMessageList(
        items: const [],
        accountId: f.patient,
        canRetry: false,
        onRetry: (_) {},
        top: const ColoredBox(key: request, color: Colors.white, child: Text('Yêu cầu tư vấn')),
        calls: calls,
      )),
    ));

    await show(const []);
    final original = tester.getRect(find.byKey(request));
    expect(original.left, 12);
    await show([
      CallLogEntry(callId: 'call', type: 'VOICE', startedAt: today,
        outcome: 'COMPLETED', connectedSeconds: 3, initiatedBy: 'PATIENT'),
    ]);
    expect(tester.getRect(find.byKey(request)), original);
    expect(find.byKey(const ValueKey('chat-call-call')), findsOneWidget);
  });

  GoogleFonts.config.allowRuntimeFetching = false;
  testWidgets(
    'sending clock ticks 3 6 9 12, respects reduced motion and stops on save or failure',
    (t) async {
      final item = ConsultationChatItem(
        'test-clock',
        f.session,
        f.patient,
        'Tin nhắn thử',
      );
      Future<void> show({bool reducedMotion = false}) => t.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: MediaQueryData(disableAnimations: reducedMotion),
            child: Scaffold(
              body: ConsultationMessageBubble(
                item: item,
                own: true,
                onRetry: () {},
              ),
            ),
          ),
        ),
      );
      await show();
      final clock = find.byKey(const ValueKey('sending-clock-test-clock'));
      Finder face(int hour) => find.descendant(
        of: clock,
        matching: find.byKey(ValueKey('sending-clock-hour-$hour')),
      );
      expect(face(3), findsOneWidget);
      await t.pump();
      await t.pump(const Duration(milliseconds: 200));
      expect(face(3), findsOneWidget);
      await t.pump(const Duration(milliseconds: 810));
      expect(face(6), findsOneWidget);
      await t.pump(const Duration(seconds: 1));
      expect(face(9), findsOneWidget);
      await t.pump(const Duration(seconds: 1));
      expect(face(12), findsOneWidget);
      await t.pump(const Duration(seconds: 1));
      expect(face(3), findsOneWidget);
      await show(reducedMotion: true);
      await t.pumpAndSettle();
      await t.pump(const Duration(seconds: 1));
      expect(face(3), findsOneWidget);
      item.delivery = ConsultationDelivery.saved;
      await show();
      await t.pumpAndSettle();
      expect(clock, findsNothing);
      expect(find.bySemanticsLabel('Máy chủ đã nhận tin nhắn'), findsOneWidget);
      item.delivery = ConsultationDelivery.sending;
      await show();
      expect(clock, findsOneWidget);
      item.delivery = ConsultationDelivery.failed;
      await show();
      await t.pumpAndSettle();
      expect(clock, findsNothing);
      expect(find.text('Chạm để gửi lại'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
    },
  );
  test(
    'calendar labels and local HH:mm use dates across midnight/month/year',
    () {
      expect(
        consultationDateLabel(DateTime(2026, 10, 18, 0, 1), today),
        'Hôm qua',
      );
      expect(
        consultationDateLabel(DateTime(2026, 10, 19, 23), today),
        'Hôm nay',
      );
      expect(
        consultationDateLabel(DateTime(2025, 12, 31, 23, 59), DateTime(2026)),
        'Hôm qua',
      );
      expect(consultationDateLabel(DateTime(2026, 9, 30), today), '30/09');
      final utc = DateTime.utc(2026, 10, 18, 22, 59);
      final local = utc.toLocal();
      expect(
        consultationTime(utc),
        '${local.hour.toString().padLeft(2, '0')}:59',
      );
    },
  );
  testWidgets(
    'header menu information uses actual details, empty opening card and no diagnostic IDs',
    (t) async {
      const photo = 'https://example.invalid/pharmacist.png';
      final r = ChatRepo()..value = detail(pharmacistAvatarUrl: photo);
      final api = Api();
      await t.pumpWidget(app(view(r, api)));
      await t.pumpAndSettle();
      expect(find.byType(AppBar), findsNothing);
      expect(find.byType(Avatar), findsOneWidget);
      expect(t.widget<Avatar>(find.byType(Avatar)).url, photo);
      expect(find.text('DS. Nguyễn Hoàng Minh Phương'), findsOneWidget);
      // Trạng thái và chủ đề mỗi thứ một dòng, không ghép bằng dấu chấm giữa.
      expect(find.text('Đang tư vấn'), findsOneWidget);
      expect(find.textContaining('Chủ đề: '), findsOneWidget);
      expect(key('opening'), findsOneWidget);
      expect(find.text(note), findsOneWidget);
      expect(find.text('Chưa có tin nhắn.'), findsOneWidget);
      expect(key('end'), findsNothing);
      await menu(t);
      expect(key('end'), findsOneWidget);
      await tap(t, find.text('Thông tin phiên'));
      expect(find.text('Thông tin phiên'), findsOneWidget);
      expect(find.text(f.session), findsNothing);
      expect(find.text(topic), findsNWidgets(2));
      expect(api.ends, isEmpty);
      expect(api.reads, isEmpty);
      await tap(t, find.byTooltip('Đóng'));
      await t.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'loading and unauthorized detail never use destination ACTIVE snapshot',
    (t) async {
      final r = ChatRepo()..held = Completer();
      final api = Api();
      await t.pumpWidget(app(view(r, api)));
      await t.pump();
      expect(find.textContaining('Đang tư vấn ·'), findsNothing);
      expect(key('voice-call'), findsNothing);
      expect(key('opening'), findsNothing);
      r.held!.complete(
        ConsultationMessagePage([], '0', false, '0', detail(id: f.event)),
      );
      await t.pumpAndSettle();
      expect(find.textContaining('Đang tư vấn ·'), findsNothing);
      expect(key('menu'), findsNothing);
      expect(key('opening'), findsNothing);
      await t.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'reverse list keeps opening then contiguous date runs in server-sequence order across pages',
    (t) async {
      final r = ChatRepo()
        ..value = detail()
        ..pageSize = 1;
      final dates = [
        DateTime(2026, 10, 18, 23, 59),
        today,
        today.add(const Duration(minutes: 1)),
        DateTime(2026, 10, 18, 23, 58),
      ];
      for (var i = 0; i < dates.length; i++) {
        r.history.add(message('m$i', i + 1, dates[i]));
      }
      await t.pumpWidget(app(view(r, Api())));
      await t.pumpAndSettle();
      final list = t.widget<ListView>(find.byType(ListView));
      expect(list.reverse, isTrue);
      t.view.physicalSize = const Size(800, 1800);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpAndSettle();
      expect(find.text('Hôm qua'), findsNWidgets(2));
      expect(find.text('Hôm nay'), findsOneWidget);
      expect(
        t.getTopLeft(key('opening')).dy,
        lessThan(t.getTopLeft(find.text('Tin nhắn m0')).dy),
      );
      for (var i = 0; i < 3; i++) {
        expect(
          t.getTopLeft(find.text('Tin nhắn m$i')).dy,
          lessThan(t.getTopLeft(find.text('Tin nhắn m${i + 1}')).dy),
        );
      }
      expect(r.reads, ['0', '1', '2', '3']);
      await t.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'send follows empty whitespace typed cleared and restored text with disabled colors',
    (t) async {
      final r = ChatRepo()..value = detail();
      await t.pumpWidget(app(view(r, Api())));
      await t.pumpAndSettle();
      IconButton send() => t.widget<IconButton>(key('message-send'));
      expect(send().onPressed, isNull);
      expect(
        send().style!.backgroundColor!.resolve({WidgetState.disabled}),
        T.n200,
      );
      expect(
        send().style!.foregroundColor!.resolve({WidgetState.disabled}),
        T.n500,
      );
      await t.enterText(key('message-input'), ' \n ');
      await t.pump();
      expect(send().onPressed, isNull);
      await t.enterText(key('message-input'), '  Nội dung\n ');
      await t.pump();
      expect(send().onPressed, isNotNull);
      await tap(t, key('message-send'));
      expect(r.sends.single.$3, '  Nội dung\n ');
      expect(send().onPressed, isNull);
      expect(t.widget<TextField>(key('message-input')).controller!.text, '');
      await t.enterText(key('message-input'), 'abc');
      await t.pump();
      await t.enterText(key('message-input'), '');
      await t.pump();
      expect(send().onPressed, isNull);
      final animated = t.widget<AnimatedBuilder>(
        find
            .descendant(
              of: find.byType(PatientConsultationChatView),
              matching: find.byType(AnimatedBuilder),
            )
            .first,
      );
      final controller = animated.animation as ConsultationChatController;
      controller.setDraft('khôi phục');
      await controller.refresh();
      await t.pumpAndSettle();
      expect(
        t.widget<TextField>(key('message-input')).controller!.text,
        'khôi phục',
      );
      expect(send().onPressed, isNotNull);
      await t.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'clock and check semantics omit fabricated pending timestamps; exact UUID retry',
    (t) async {
      final r = ChatRepo()
        ..value = detail()
        ..heldSend = Completer();
      await t.pumpWidget(app(view(r, Api())));
      await t.pumpAndSettle();
      await t.enterText(key('message-input'), '  giữ nguyên 😀\n');
      await tap(t, key('message-send'));
      expect(find.bySemanticsLabel('Đang gửi'), findsOneWidget);
      final first = r.sends.single;
      expect(find.text(consultationTime(today)), findsNothing);
      r.failSend = true;
      r.heldSend!.complete();
      r.heldSend = null;
      await t.pumpAndSettle();
      expect(find.text('Chạm để gửi lại'), findsOneWidget);
      expect(
        find.textContaining('Chưa xác nhận được tin nhắn.'),
        findsOneWidget,
      );
      r.failSend = false;
      await tap(t, find.text('Chạm để gửi lại'));
      expect(r.sends, [first, first]);
      expect(
        find.bySemanticsLabel(RegExp('Máy chủ đã nhận tin nhắn')),
        findsOneWidget,
      );
      expect(find.text('Đã lưu'), findsNothing);
      await t.pumpWidget(const SizedBox());
    },
  );
  for (final code in [4014, 4013]) {
    testWidgets('failure $code has no actionable retry', (t) async {
      final r = ChatRepo()
        ..value = detail()
        ..sendFailure = ConsultationFailure(409, code);
      await t.pumpWidget(app(view(r, Api())));
      await t.pumpAndSettle();
      await t.enterText(key('message-input'), 'giữ nguyên');
      await tap(t, key('message-send'));
      expect(find.text('Chạm để gửi lại'), findsNothing);
      expect(
        find.textContaining(code == 4014 ? 'trùng mã' : 'không còn nhận'),
        findsOneWidget,
      );
      expect(r.sends.length, 1);
      await t.pumpWidget(const SizedBox());
    });
  }
  testWidgets(
    'completion removes retry and composer while preserving failed history',
    (t) async {
      final r = ChatRepo()
        ..value = detail()
        ..failSend = true;
      final api = Api();
      await t.pumpWidget(app(view(r, api)));
      await t.pumpAndSettle();
      await t.enterText(key('message-input'), 'nội dung chưa xác nhận');
      await tap(t, key('message-send'));
      expect(find.text('Chạm để gửi lại'), findsOneWidget);
      r.value = detail(status: ConsultationStatus.completed);
      await t.pump(const Duration(seconds: 5));
      await t.pumpAndSettle();
      expect(key('message-input'), findsNothing);
      expect(key('message-send'), findsNothing);
      expect(find.text('Chạm để gửi lại'), findsNothing);
      expect(find.text('nội dung chưa xác nhận'), findsOneWidget);
      expect(api.reads, [f.session]);
      await t.pumpWidget(const SizedBox());
    },
  );
  for (final rated in [false, true]) {
    testWidgets(
      'completed ${rated ? 'rated' : 'unrated'} exact footer duration and complaint route',
      (t) async {
        final r = ChatRepo()
          ..value = detail(
            status: ConsultationStatus.completed,
            start: today.subtract(const Duration(minutes: 27, seconds: 59)),
            end: today,
          );
        final api = Api()..value = workspace(rating: rated ? 5 : null);
        RouteSettings? route;
        await t.pumpWidget(app(view(r, api), routing: (s) => route = s));
        await t.pumpAndSettle();
        expect(find.text('Kết thúc lúc'), findsOneWidget);
        expect(find.text('27 phút'), findsOneWidget);
        expect(find.text('Chỉ đọc'), findsNothing);
        expect(find.textContaining('Đang tư vấn ·'), findsNothing);
        expect(key('voice-call'), findsNothing);
        expect(key('rate'), rated ? findsNothing : findsOneWidget);
        expect(find.textContaining('Quyền xem hồ sơ sức khỏe'), findsOneWidget);
        await t.pump(const Duration(seconds: 15));
        await t.pumpAndSettle();
        expect(api.reads, [f.session]);
        await tap(t, key('complaint'));
        expect(route!.name, 's42');
        expect(route!.arguments, f.session);
        await t.pumpWidget(const SizedBox());
      },
    );
  }
  testWidgets('ended panel fills half the screen and "Về trang chủ" returns to the first route', (t) async {
    final r = ChatRepo()
      ..value = detail(
        status: ConsultationStatus.completed,
        start: today.subtract(const Duration(minutes: 5)),
        end: today,
      );
    await t.pumpWidget(app(Builder(
      builder: (c) => TextButton(
        onPressed: () => Navigator.of(c).push(MaterialPageRoute<void>(builder: (_) => view(r, Api()))),
        child: const Text('home'),
      ),
    )));
    await t.tap(find.text('home'));
    await t.pumpAndSettle();
    final panel = key('ended-panel');
    final screen = t.view.physicalSize.height / t.view.devicePixelRatio;
    expect(t.getSize(panel).height, greaterThanOrEqualTo(screen * .5 - 1));
    expect(find.descendant(of: panel, matching: find.textContaining(' · ')), findsNothing);
    // Fixture name already starts with "DS." — it must not become "DS. DS. …".
    expect(find.descendant(of: panel, matching: find.text('DS. Nguyễn Hoàng Minh Phương')), findsOneWidget);
    expect(find.text('DS. DS. Nguyễn Hoàng Minh Phương'), findsNothing);
    await tap(t, key('home'));
    expect(find.text('home'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });
  for (final reversed in [false, true]) {
    testWidgets(
      'completed ${reversed ? 'reversed' : 'missing'} dates use honest fallback',
      (t) async {
        final r = ChatRepo()
          ..value = detail(
            status: ConsultationStatus.completed,
            start: reversed ? today.add(const Duration(minutes: 1)) : null,
            end: reversed ? today : null,
          );
        await t.pumpWidget(app(view(r, Api())));
        await t.pumpAndSettle();
        expect(find.textContaining('Chưa có thời lượng'), findsOneWidget);
        if (!reversed) {
          expect(find.textContaining('Chưa có giờ kết thúc'), findsOneWidget);
        }
        await t.pumpWidget(const SizedBox());
      },
    );
  }
  for (final invalid in ['failure', 'wrong-id', 'wrong-patient', 'active']) {
    testWidgets('rating $invalid remains unknown with retry and complaint', (
      t,
    ) async {
      final r = ChatRepo()
        ..value = detail(status: ConsultationStatus.completed);
      final api = Api();
      if (invalid == 'failure') {
        api.failure = const ConsultationException(404, 'missing');
      }
      if (invalid == 'wrong-id') api.value = workspace(id: f.event);
      if (invalid == 'wrong-patient') {
        api.value = workspace(patient: f.pharmacist);
      }
      if (invalid == 'active') api.value = workspace(status: 'ACTIVE');
      await t.pumpWidget(app(view(r, api)));
      await t.pumpAndSettle();
      expect(key('rate'), findsNothing);
      expect(key('rating-retry'), findsOneWidget);
      expect(key('complaint'), findsOneWidget);
      api.failure = null;
      api.value = workspace();
      await tap(t, key('rating-retry'));
      expect(key('rate'), findsOneWidget);
      expect(api.reads.length, 2);
      await t.pumpWidget(const SizedBox());
    });
  }
  for (final result in [true, false, null]) {
    testWidgets(
      'S35 $result return refreshes metadata without inferring a rating',
      (t) async {
        final r = ChatRepo()
          ..value = detail(status: ConsultationStatus.completed);
        final api = Api();
        final nav = GlobalKey<NavigatorState>();
        RouteSettings? route;
        await t.pumpWidget(
          app(view(r, api), nav: nav, routing: (s) => route = s),
        );
        await t.pumpAndSettle();
        await tap(t, key('rate'));
        expect(route!.name, 's35');
        expect(route!.arguments, f.session);
        expect(api.reads.length, 1);
        api.value = workspace(rating: result == true ? 4 : null);
        nav.currentState!.pop(result);
        await t.pumpAndSettle();
        expect(api.reads.length, 2);
        expect(key('rate'), result == true ? findsNothing : findsOneWidget);
        await t.pumpWidget(const SizedBox());
      },
    );
  }
  testWidgets(
    'rating loading and late account read never expose an unrated action',
    (t) async {
      final accounts = StreamController<String?>.broadcast(sync: true);
      final r = ChatRepo()
        ..value = detail(status: ConsultationStatus.completed);
      final api = Api()..held = Completer();
      await t.pumpWidget(app(view(r, api, accounts: accounts.stream)));
      await t.pumpAndSettle();
      expect(find.text('Đang kiểm tra đánh giá…'), findsOneWidget);
      expect(key('rate'), findsNothing);
      expect(key('complaint'), findsOneWidget);
      r.accountId = null;
      accounts.add(null);
      await t.pump();
      api.held!.complete(workspace());
      await t.pumpAndSettle();
      expect(key('rate'), findsNothing);
      expect(key('complaint'), findsNothing);
      await t.pumpWidget(const SizedBox());
      await accounts.close();
    },
  );
  testWidgets('late session metadata cannot overwrite replacement session', (
    t,
  ) async {
    final a = ChatRepo()..value = detail(status: ConsultationStatus.completed);
    final api = Api()..held = Completer();
    await t.pumpWidget(app(view(a, api)));
    await t.pumpAndSettle();
    final b = ChatRepo()
      ..value = detail(status: ConsultationStatus.completed, id: f.event);
    final next = Api()..value = workspace(id: f.event, rating: 5);
    await t.pumpWidget(app(view(b, next)));
    await t.pumpAndSettle();
    api.held!.complete(workspace());
    await t.pumpAndSettle();
    expect(key('rate'), findsNothing);
    expect(key('rating-retry'), findsNothing);
    expect(next.reads, [f.event]);
    await t.pumpWidget(const SizedBox());
  });
  testWidgets('end confirmation invalidation blocks POST', (t) async {
    final accounts = StreamController<String?>.broadcast(sync: true);
    final r = ChatRepo()..value = detail();
    final api = Api();
    final routed = <RouteSettings>[];
    await t.pumpWidget(
      app(view(r, api, accounts: accounts.stream), routing: routed.add),
    );
    await t.pumpAndSettle();
    await finish(t);
    r.accountId = null;
    accounts.add(null);
    await t.pump();
    await tap(
      t,
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.text('Kết thúc'),
      ),
    );
    expect(api.ends, isEmpty);
    expect(routed, isEmpty);
    await t.pumpWidget(const SizedBox());
    await accounts.close();
  });
  testWidgets(
    'double end taps only submit once; stale response is discarded on account change',
    (t) async {
      final accounts = StreamController<String?>.broadcast(sync: true);
      final r = ChatRepo()..value = detail();
      final api = Api()..heldEnd = Completer();
      final routed = <RouteSettings>[];
      await t.pumpWidget(
        app(view(r, api, accounts: accounts.stream), routing: routed.add),
      );
      await t.pumpAndSettle();
      await finish(t);
      await tap(
        t,
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text('Kết thúc'),
        ),
      );
      await menu(t);
      expect(t.widget<PopupMenuItem<String>>(key('end')).enabled, isFalse);
      t.state<NavigatorState>(find.byType(Navigator)).pop();
      await t.pumpAndSettle();
      r.accountId = null;
      accounts.add(null);
      await t.pump();
      api.heldEnd!.complete(workspace());
      await t.pumpAndSettle();
      expect(api.ends, [f.session]);
      expect(routed, isEmpty);
      await t.pumpWidget(const SizedBox());
      await accounts.close();
    },
  );
  for (final video in [false, true]) {
    testWidgets(
      '${video ? 'video' : 'voice'} call reuses permission and exact session API action',
      (t) async {
        final r = ChatRepo()..value = detail();
        final api = Api();
        final permissions = <bool>[];
        await t.pumpWidget(
          app(
            view(
              r,
              api,
              permissions: (v) async {
                permissions.add(v);
                return true;
              },
            ),
          ),
        );
        await t.pumpAndSettle();
        await tap(t, key(video ? 'video-call' : 'voice-call'));
        expect(permissions, [video]);
        expect(api.calls, [(f.session, video ? 'VIDEO' : 'VOICE')]);
        expect(find.text('Gọi tạm thời chưa khả dụng.'), findsOneWidget);
        await t.pump(const Duration(seconds: 5));
        await t.pumpWidget(const SizedBox());
      },
    );
  }
  testWidgets(
    'late call permission and start cannot open for a changed account',
    (t) async {
      final accounts = StreamController<String?>.broadcast(sync: true);
      final permission = Completer<bool>();
      final r = ChatRepo()..value = detail();
      final api = Api();
      await t.pumpWidget(
        app(
          view(
            r,
            api,
            accounts: accounts.stream,
            permissions: (_) => permission.future,
          ),
        ),
      );
      await t.pumpAndSettle();
      await tap(t, key('voice-call'));
      r.accountId = null;
      accounts.add(null);
      await t.pump();
      permission.complete(true);
      await t.pumpAndSettle();
      expect(api.calls, isEmpty);
      await t.pump(const Duration(seconds: 5));
      await t.pumpWidget(const SizedBox());
      await accounts.close();
      final secondAccounts = StreamController<String?>.broadcast(sync: true);
      final second = ChatRepo()..value = detail();
      final next = Api()..heldCall = Completer();
      await t.pumpWidget(
        app(
          view(
            second,
            next,
            accounts: secondAccounts.stream,
            permissions: (_) async => true,
          ),
        ),
      );
      await t.pumpAndSettle();
      await tap(t, key('video-call'));
      second.accountId = null;
      secondAccounts.add(null);
      await t.pump();
      next.heldCall!.complete(
        const CallInfo(
          callId: 'synthetic-call',
          sessionId: f.session,
          type: 'VIDEO',
          roomId: 'room',
          appId: 1,
          userId: f.patient,
          token: 'synthetic',
        ),
      );
      await t.pumpAndSettle();
      expect(next.cancelledCalls, ['synthetic-call']);
      expect(find.byType(PatientConsultationChatView), findsOneWidget);
      await t.pumpWidget(const SizedBox());
      await secondAccounts.close();
    },
  );
  testWidgets(
    'shared pharmacist own and peer bubbles preserve role neutral colors',
    (t) async {
      var retries = 0;
      final own = ConsultationChatItem(
        'own',
        f.session,
        f.pharmacist,
        'Lời khuyên của dược sĩ',
        delivery: ConsultationDelivery.saved,
        message: message('own', 1, today),
      );
      final peer = ConsultationChatItem(
        'peer',
        f.session,
        f.patient,
        'Cảm ơn dược sĩ',
        delivery: ConsultationDelivery.failed,
      )..failure = const ConsultationFailure(0, 0);
      await t.pumpWidget(
        app(
          Scaffold(
            body: Column(
              children: [
                ConsultationMessageBubble(
                  item: own,
                  own: true,
                  onRetry: () => retries++,
                ),
                ConsultationMessageBubble(
                  item: peer,
                  own: false,
                  onRetry: () => retries++,
                ),
              ],
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(
        (t
                    .widget<Container>(
                      find.byKey(const ValueKey('message-own')),
                    )
                    .decoration
                as BoxDecoration)
            .color,
        T.green,
      );
      expect(
        (t
                    .widget<Container>(
                      find.byKey(const ValueKey('message-peer')),
                    )
                    .decoration
                as BoxDecoration)
            .color,
        T.shell, // tin của bên kia: bong bóng trắng ở cả hai app
      );
      expect(find.text('Chạm để gửi lại'), findsNothing);
      expect(retries, 0);
      await t.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'typing another message while send is held keeps queue available',
    (t) async {
      final r = ChatRepo()
        ..value = detail()
        ..heldSend = Completer();
      final api = Api();
      await t.pumpWidget(app(view(r, api)));
      await t.pumpAndSettle();
      await t.enterText(key('message-input'), '  tin thứ nhất  ');
      await tap(t, key('message-send'));
      await t.enterText(key('message-input'), 'tin thứ hai');
      await t.pump();
      expect(t.widget<IconButton>(key('message-send')).onPressed, isNotNull);
      await tap(t, key('message-send'));
      expect(r.sends.length, 1);
      r.heldSend!.complete();
      r.heldSend = null;
      await t.pumpAndSettle();
      expect(r.sends.map((s) => s.$3), ['  tin thứ nhất  ', 'tin thứ hai']);
      expect(r.sends.first.$2, isNot(r.sends.last.$2));
      await t.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'resume supersedes an older pending rating read without poll refreshes',
    (t) async {
      final r = ChatRepo()
        ..value = detail(status: ConsultationStatus.completed);
      final api = Api()..held = Completer();
      final old = api.held!;
      await t.pumpWidget(app(view(r, api)));
      await t.pumpAndSettle();
      expect(api.reads.length, 1);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await t.pump();
      api.held = null;
      api.value = workspace(rating: 5);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await t.pumpAndSettle();
      expect(api.reads.length, 2);
      old.complete(workspace());
      await t.pumpAndSettle();
      expect(key('rate'), findsNothing);
      expect(key('rating-retry'), findsNothing);
      await t.pump(const Duration(seconds: 15));
      await t.pumpAndSettle();
      expect(api.reads.length, 2);
      await t.pumpWidget(const SizedBox());
    },
  );
  testWidgets('an open overflow cannot act on a replacement session', (
    t,
  ) async {
    final a = ChatRepo()..value = detail();
    final api = Api();
    final nav = GlobalKey<NavigatorState>();
    await t.pumpWidget(app(view(a, api), nav: nav));
    await t.pumpAndSettle();
    await menu(t);
    final b = ChatRepo()..value = detail(id: f.event);
    final next = Api();
    await t.pumpWidget(app(view(b, next), nav: nav));
    await t.pump(const Duration(milliseconds: 300));
    await tap(t, key('end'));
    expect(find.byType(AlertDialog), findsNothing);
    expect(api.ends, isEmpty);
    expect(next.ends, isEmpty);
    await t.pumpWidget(const SizedBox());
  });
  testWidgets(
    'late end response cannot mark a replacement session or open rating',
    (t) async {
      final a = ChatRepo()..value = detail();
      final api = Api()..heldEnd = Completer();
      final nav = GlobalKey<NavigatorState>();
      final routes = <RouteSettings>[];
      await t.pumpWidget(app(view(a, api), nav: nav, routing: routes.add));
      await t.pumpAndSettle();
      await finish(t);
      await tap(
        t,
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text('Kết thúc'),
        ),
      );
      final b = ChatRepo()..value = detail(id: f.event);
      final next = Api();
      await t.pumpWidget(app(view(b, next), nav: nav, routing: routes.add));
      await t.pumpAndSettle();
      api.heldEnd!.complete(workspace());
      await t.pumpAndSettle();
      expect(key('message-input'), findsOneWidget);
      expect(key('complaint'), findsNothing);
      expect(routes, isEmpty);
      await t.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'server completed poll during end still opens S35 once after exact end success',
    (t) async {
      final r = ChatRepo()..value = detail();
      final api = Api()..heldEnd = Completer();
      final routes = <RouteSettings>[];
      final nav = GlobalKey<NavigatorState>();
      await t.pumpWidget(app(view(r, api), nav: nav, routing: routes.add));
      await t.pumpAndSettle();
      await finish(t);
      await tap(
        t,
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text('Kết thúc'),
        ),
      );
      r.value = detail(status: ConsultationStatus.completed);
      await t.pump(const Duration(seconds: 5));
      await t.pumpAndSettle();
      expect(routes, isEmpty);
      expect(key('message-input'), findsNothing);
      api.heldEnd!.complete(workspace());
      await t.pumpAndSettle();
      expect(routes.map((s) => s.name), ['s35']);
      expect(routes.single.arguments, f.session);
      nav.currentState!.pop(false);
      await t.pumpAndSettle();
      await t.pump(const Duration(seconds: 15));
      await t.pumpAndSettle();
      expect(routes.length, 1);
      expect(key('rate'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'non-completed end response never claims completion or opens rating',
    (t) async {
      final r = ChatRepo()..value = detail();
      final api = Api()..value = workspace(status: 'ACTIVE');
      final routes = <RouteSettings>[];
      await t.pumpWidget(app(view(r, api), routing: routes.add));
      await t.pumpAndSettle();
      await finish(t);
      await tap(
        t,
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text('Kết thúc'),
        ),
      );
      expect(find.text('Phiên tư vấn đã kết thúc.'), findsNothing);
      expect(find.text(endFailed), findsOneWidget);
      expect(key('message-input'), findsOneWidget);
      expect(routes, isEmpty);
      await t.pump(const Duration(seconds: 5));
      await t.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'invalid input retains validation and raw text with plain user copy',
    (t) async {
      final r = ChatRepo()..value = detail();
      final api = Api();
      await t.pumpWidget(app(view(r, api)));
      await t.pumpAndSettle();
      const text = 'nội dung\u0000không hợp lệ';
      await t.enterText(key('message-input'), text);
      await tap(t, key('message-send'));
      expect(r.sends, isEmpty);
      expect(
        find.text(
          'Nhập tin nhắn không trống, tối đa 4000 ký tự và không chứa ký tự không hợp lệ.',
        ),
        findsOneWidget,
      );
      expect(find.textContaining('NUL'), findsNothing);
      expect(t.widget<TextField>(key('message-input')).controller!.text, text);
      await t.pumpWidget(const SizedBox());
    },
  );
}
