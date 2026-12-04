// Bộ chat chung: gửi trong lúc một lượt tải đang chạy, kết thúc phiên áp dụng ngay, và chat
// của bệnh nhân kết thúc / đánh giá (DFOI-245, DFOI-49). Fake hoàn toàn, không mạng.
import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:drfamilyoi_mobile_pharmacist/features/consultation/consultation_api.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/consultation_chat_controller.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/consultation_models.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/consultation_routing.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/consultation_runtime.dart';
import 'package:drfamilyoi_mobile_pharmacist/screens/consultation/consultation_chat_view.dart';

import 'consultation_chat_test.dart' show ChatRepo, store, flush, dest, msg;
import 'consultation_test.dart' as f show patient, pharmacist, session, event, detail;

void main() {
  GoogleFonts.config.allowRuntimeFetching = false;

  group('controller', () {
    test('a send during an in-flight refresh is queued and POSTed once afterwards, same UUID and text', () async {
      final r = ChatRepo();
      final c = store(r);
      c.setVisible(true);
      await flush();
      r.held = Completer();
      final pending = c.refresh();
      c.setDraft('  Gửi lúc đang tải 😀\n');
      expect(c.canSend, isTrue);
      expect(await c.send(), isTrue);
      // Chưa POST khi GET còn treo; tin hiện là đang gửi, ô nhập đã chuyển thành bong bóng.
      expect(r.sends, isEmpty);
      expect(c.items.single.delivery, ConsultationDelivery.sending);
      expect(c.items.single.content, '  Gửi lúc đang tải 😀\n');
      expect(c.draft, '');

      final held = r.held!;
      r.held = null;
      held.complete(ConsultationMessagePage([], '0', false, '0', r.value));
      await pending;
      await flush();
      expect(r.sends, [(f.session, f.event, '  Gửi lúc đang tải 😀\n')]);
      expect(c.items.single.delivery, ConsultationDelivery.saved);
      c.dispose();
    });

    test('a retry bypasses a refresh with the exact same request', () async {
      final r = ChatRepo()..failSend = true;
      final c = store(r);
      c.setVisible(true);
      await flush();
      c.setDraft('exact');
      await c.send();
      expect(c.items.single.delivery, ConsultationDelivery.failed);
      r.failSend = false;
      r.held = Completer();
      final pending = c.refresh();
      final retry = c.retry(f.event);
      expect(r.sends.length, 2);
      final held = r.held!;
      r.held = null;
      held.complete(ConsultationMessagePage([], '0', false, '0', r.value));
      await pending;
      await retry;
      await flush();
      expect(r.sends.length, 2);
      expect(r.sends[0], r.sends[1]);
      expect(c.items.single.delivery, ConsultationDelivery.saved);
      c.dispose();
    });

    // Gửi lúc GET đang treo, rồi phiên đóng trước khi tới lượt: không POST, báo 4013 tại chỗ.
    Future<void> closedBeforeTurn({required bool byMark}) async {
      final r = ChatRepo();
      final c = store(r);
      c.setVisible(true);
      await flush();
      r.held = Completer();
      final pending = c.refresh();
      c.setDraft('muộn');
      expect(await c.send(), isTrue);
      if (byMark) c.markCompleted();
      final held = r.held!;
      r.held = null;
      if (!byMark) r.value = f.detail(ConsultationStatus.completed);
      held.complete(ConsultationMessagePage([], '0', false, '0', r.value));
      await pending;
      await flush();
      expect(r.sends, isEmpty);
      final item = c.items.single;
      expect(item.delivery, ConsultationDelivery.failed);
      expect(item.failure!.code, 4013);
      expect(item.failure!.message, 'Cuộc tư vấn không còn nhận tin nhắn mới.');
      // Không đụng quyền: thử lại vẫn là một lần gửi lại y nguyên, để máy chủ trả lời.
      await c.retry(f.event);
      expect(r.sends, [(f.session, f.event, 'muộn')]);
      c.dispose();
    }

    test('a queued send is not POSTed once markCompleted closed the session', () => closedBeforeTurn(byMark: true));
    test('a queued send is not POSTed once the GET reports COMPLETED', () => closedBeforeTurn(byMark: false));

    test('a priority retry reconciles an already saved UUID without another copy', () async {
      final r = ChatRepo()..failSend = true;
      final c = store(r);
      c.setVisible(true);
      await flush();
      c.setDraft('exact');
      await c.send();
      expect(c.items.single.delivery, ConsultationDelivery.failed);
      r.failSend = false;
      r.held = Completer();
      final pending = c.refresh();
      // The server saved the original POST but its response was lost.
      final saved = msg(f.event, '1', content: 'exact', sender: f.patient);
      r.history.add(saved);
      final retry = c.retry(f.event);
      final held = r.held!;
      r.held = null;
      held.complete(ConsultationMessagePage([saved], '1', false, '1', r.value));
      await pending;
      await retry;
      await flush();
      expect(r.sends.length, 2);
      expect(r.history.length, 1);
      expect(c.items.single.delivery, ConsultationDelivery.saved);
      c.dispose();
    });

    test('markCompleted locks the composer at once and a stale ACTIVE read does not reopen it', () async {
      final r = ChatRepo();
      final c = store(r);
      c.setVisible(true);
      await flush();
      expect(c.canCompose, isTrue);
      final at = DateTime.utc(2026, 10, 13, 3);
      c.markCompleted(endedAt: at);
      expect(c.canCompose, isFalse);
      expect(c.current!.session.status, ConsultationStatus.completed);
      expect(c.current!.session.endedAt, at);

      await c.refresh(); // r.value vẫn ACTIVE: một GET cũ
      expect(c.canCompose, isFalse);
      expect(c.current!.session.status, ConsultationStatus.completed);
      expect(c.current!.session.endedAt, at); // giờ kết thúc không mất theo GET cũ
      r.readFailure = const ConsultationFailure(0, 0); // lượt tải lỗi cũng vậy
      await c.refresh();
      expect(c.canCompose, isFalse);
      c.dispose();
    });

    test('no signed-in account: not loading forever, shows the expired-session error', () {
      final c = store(ChatRepo()..accountId = null, role: ConsultationRole.pharmacist);
      c.setVisible(true);
      expect(c.loading, isFalse);
      expect(c.error?.status, 401);
      expect(c.accountValid, isFalse);
      c.dispose();
    });
  });

  group('patient chat: end and rate', () {
    late ChatRepo repo;
    late int ends;
    late List<Object?> rated;

    setUp(() {
      repo = ChatRepo();
      ends = 0;
      rated = [];
    });

    ConsultationApi api({int status = 200, Object? body}) => ConsultationApi(
          baseUrl: 'https://be.test',
          accessToken: () => 'tok',
          client: MockClient((r) async {
            if (r.method == 'GET') {
              return http.Response(jsonEncode([{
                'id': f.session, 'status': 'COMPLETED', 'patientId': f.patient,
                'pharmacistId': f.pharmacist, 'topic': 'Topic',
              }]), 200);
            }
            expect(r.method, 'POST');
            expect(r.url.path, '/api/v1/consultations/${f.session}/end');
            ends++;
            final reply = body ?? (status == 200
                ? {
                    'id': f.session,
                    'status': 'COMPLETED',
                    'topic': 'Topic',
                    'patientId': f.patient,
                    'pharmacistId': f.pharmacist,
                    'patientName': 'Patient',
                    'pharmacistName': 'DS Test',
                    'endedAt': '2026-10-13T03:00:00Z',
                  }
                : {'error': 'forbidden: not a participant'});
            return http.Response.bytes(utf8.encode(jsonEncode(reply)), status,
                headers: {'content-type': 'application/json'});
          }),
        );

    Future<void> open(WidgetTester tester, ConsultationStatus status, ConsultationApi api) async {
      repo.value = f.detail(status);
      await tester.pumpWidget(MaterialApp(
        navigatorObservers: [consultationRouteObserver],
        home: PatientConsultationChatView(
          destination: dest(status),
          repository: repo,
          api: api,
          pushes: const Stream.empty(),
          reconnections: const Stream<void>.empty(),
          accounts: const Stream<String?>.empty(),
        ),
        onGenerateRoute: (s) {
          if (s.name == 's35') rated.add(s.arguments);
          return MaterialPageRoute<void>(settings: s, builder: (_) => Scaffold(body: Text('S35 ${s.arguments}')));
        },
      ));
      await tester.pumpAndSettle();
    }

    TextField input(WidgetTester tester) =>
        tester.widget<TextField>(find.byKey(const ValueKey('consultation-message-input'), skipOffstage: false));

    testWidgets('ACTIVE: "Kết thúc" confirms, ends once, locks the composer and opens S35 once', (tester) async {
      await open(tester, ConsultationStatus.active, api());
      expect(input(tester).enabled, isTrue);
      expect(find.byKey(const ValueKey('consultation-rate')), findsNothing);

      await tester.tap(find.byKey(const ValueKey('consultation-menu')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('consultation-end')));
      await tester.pumpAndSettle();
      expect(find.text('Huỷ'), findsOneWidget);
      // Đổi ý: không gọi máy chủ.
      await tester.tap(find.text('Huỷ'));
      await tester.pumpAndSettle();
      expect(ends, 0);

      await tester.tap(find.byKey(const ValueKey('consultation-menu')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('consultation-end')));
      await tester.pumpAndSettle();
      await tester.tap(find.descendant(of: find.byType(AlertDialog), matching: find.text('Kết thúc')));
      await tester.pumpAndSettle();
      expect(ends, 1);
      // Máy chủ fake vẫn trả ACTIVE ở GET: kết quả của /end vẫn thắng.
      expect(find.byKey(const ValueKey('consultation-message-input'), skipOffstage: false), findsNothing);
      expect(rated, [f.session]);
      expect(find.text('S35 ${f.session}'), findsOneWidget);

      // Quay lại chat: chỉ đọc, có nút đánh giá, không còn "Kết thúc".
      tester.state<NavigatorState>(find.byType(Navigator)).pop();
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('consultation-end')), findsNothing);
      expect(find.byKey(const ValueKey('consultation-rate')), findsOneWidget);
      expect(rated.length, 1);
      await tester.pump(const Duration(seconds: 5)); // snackbar
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('a refused end shows the API message and changes nothing', (tester) async {
      await open(tester, ConsultationStatus.active, api(status: 403));
      await tester.tap(find.byKey(const ValueKey('consultation-menu')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('consultation-end')));
      await tester.pumpAndSettle();
      await tester.tap(find.descendant(of: find.byType(AlertDialog), matching: find.text('Kết thúc')));
      await tester.pumpAndSettle();
      expect(ends, 1);
      expect(find.text('Bạn không có quyền với phiên tư vấn này.'), findsOneWidget);
      expect(input(tester).enabled, isTrue);
      expect(rated, isEmpty);
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('an unexpected end failure shows a generic message and re-enables "Kết thúc"', (tester) async {
      await open(tester, ConsultationStatus.active, api(body: const <Object>[])); // thân lạ: TypeError
      await tester.tap(find.byKey(const ValueKey('consultation-menu')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('consultation-end')));
      await tester.pumpAndSettle();
      await tester.tap(find.descendant(of: find.byType(AlertDialog), matching: find.text('Kết thúc')));
      await tester.pumpAndSettle();
      expect(ends, 1);
      expect(find.text(endFailed), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('consultation-menu')));
      await tester.pumpAndSettle();
      expect(tester.widget<PopupMenuItem<String>>(find.byKey(const ValueKey('consultation-end'))).enabled, isTrue);
      tester.state<NavigatorState>(find.byType(Navigator)).pop();
      await tester.pumpAndSettle();
      expect(input(tester).enabled, isTrue);
      expect(rated, isEmpty);
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('COMPLETED: no end action; "Đánh giá dược sĩ" opens S35 with the session id', (tester) async {
      await open(tester, ConsultationStatus.completed, api());
      expect(find.byKey(const ValueKey('consultation-end')), findsNothing);
      expect(find.byKey(const ValueKey('consultation-message-input'), skipOffstage: false), findsNothing);
      final rate = find.byKey(const ValueKey('consultation-rate'));
      await tester.ensureVisible(rate);
      await tester.tap(rate);
      await tester.pumpAndSettle();
      expect(rated, [f.session]);
      expect(find.text('S35 ${f.session}'), findsOneWidget);
      expect(ends, 0);
      await tester.pumpWidget(const SizedBox());
    });
  });
}
