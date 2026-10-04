import 'dart:async';
import 'dart:convert';

import 'package:drfamilyoi_mobile_pharmacist/features/ai/ai_chat_api.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/ai/ai_chat_controller.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/ai/voice_input.dart';
import 'package:drfamilyoi_mobile_pharmacist/mode_switch.dart' show onSignedOut;
import 'package:drfamilyoi_mobile_pharmacist/prototype/screens/screens_ai.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

http.Response _json(Object body, [int status = 200]) =>
    // Không có charset: Spring trả application/json trơn, phải tự giải UTF-8.
    http.Response.bytes(utf8.encode(jsonEncode(body)), status,
        headers: {'content-type': 'application/json'});

AiChatApi _api(MockClient client, {String? token = 'tok', Duration? timeout}) => AiChatApi(
      client: client,
      baseUrl: 'https://be.test/',
      accessToken: () => token,
      timeout: timeout ?? const Duration(seconds: 60),
    );

const _q = [AiTurn.user('Tôi uống Amoxicillin được không?')];

/// Api giả: [handler] quyết định mỗi lần gửi; [sent] giữ body của từng lần.
class _FakeApi extends AiChatApi {
  _FakeApi(this.handler) : super(accessToken: () => 'tok');
  final Future<AiReply> Function(List<AiTurn> turns) handler;
  final sent = <List<AiTurn>>[];
  @override
  Future<AiReply> send(List<AiTurn> turns) {
    sent.add(List.of(turns));
    return handler(turns);
  }
}

Future<AiReply> _ok(List<AiTurn> _) async => const AiReply(reply: 'trả lời');

/// Micro giả: test tự "nói" qua [say]; [stops] đếm số lần bị dừng.
class _FakeVoice extends VoiceInput {
  _FakeVoice({this.available = true});
  final bool available;
  void Function(String words)? _words;
  void Function()? _done;
  var stops = 0;

  void say(String words) => _words!(words);

  @override
  Future<bool> start({required void Function(String words) onWords, required void Function() onDone}) async {
    if (!available) return false;
    _words = onWords;
    _done = onDone;
    return true;
  }

  @override
  Future<void> stop() async {
    stops++;
    _done?.call();
  }
}

void main() {
  // onSignedOut() đụng rootNavigatorKey, cần binding kể cả trong test thường.
  TestWidgetsFlutterBinding.ensureInitialized();

  group('AiChatApi', () {
    test('gửi hội thoại kèm token, đọc đủ trường', () async {
      late http.Request sent;
      final api = _api(MockClient((req) async {
        sent = req;
        return _json({
          'reply': 'Bác **không nên** dùng Amoxicilin.',
          'risk': 'HIGH',
          'citations': [
            {'type': 'monograph', 'id': 'm1', 'label': 'Chuyên luận Amoxicilin'},
            'rác',
          ],
          'unverified': ['Xyzamol'],
          'actions': ['ASK_PHARMACIST'],
          'trace': ['find_drugs …'],
        });
      }));

      final r = await api.send(_q);

      expect(sent.url.toString(), 'https://be.test/ai/chat');
      expect(sent.headers['Authorization'], 'Bearer tok');
      expect(jsonDecode(sent.body), {
        'messages': [
          {'role': 'user', 'content': 'Tôi uống Amoxicillin được không?'},
        ],
      });
      expect(r.reply, 'Bác **không nên** dùng Amoxicilin.');
      expect(r.risk, 'HIGH');
      expect(r.citations.map((c) => c.label), ['Chuyên luận Amoxicilin']);
      expect(r.unverified, ['Xyzamol']);
      expect(r.askPharmacist, isTrue);
    });

    test('risk lạ thành CAUTION, thiếu actions thì không có chip', () async {
      final api = _api(MockClient((_) async => _json({'reply': 'ok', 'risk': 'WAT'})));
      final r = await api.send(_q);
      expect(r.risk, 'CAUTION');
      expect(r.askPharmacist, isFalse);
      expect(r.citations, isEmpty);
    });

    for (final (status, message) in [
      (401, AiChatApi.expired),
      (429, AiChatApi.tooMany),
      (503, AiChatApi.off),
      (400, AiChatApi.invalid),
      (502, AiChatApi.busy),
      (500, AiChatApi.busy),
    ]) {
      test('HTTP $status → "$message"', () async {
        final api = _api(MockClient((_) async => _json({'error': 'x'}, status)));
        await expectLater(api.send(_q),
            throwsA(isA<AiChatException>().having((e) => e.message, 'message', message)));
      });
    }

    test('không có phiên thì không gọi mạng', () async {
      var called = false;
      final api = _api(MockClient((_) async {
        called = true;
        return _json({});
      }), token: null);
      await expectLater(api.send(_q),
          throwsA(isA<AiChatException>().having((e) => e.message, 'message', AiChatApi.expired)));
      expect(called, isFalse);
    });

    test('JSON hỏng hoặc thiếu reply → busy', () async {
      for (final body in ['<html>', '[]', '{"risk":"HIGH"}']) {
        final api = _api(MockClient((_) async => http.Response(body, 200)));
        await expectLater(api.send(_q),
            throwsA(isA<AiChatException>().having((e) => e.message, 'message', AiChatApi.busy)));
      }
    });

    test('quá timeout → busy', () async {
      final api = _api(
          MockClient((_) => Completer<http.Response>().future),
          timeout: const Duration(milliseconds: 20));
      await expectLater(api.send(_q),
          throwsA(isA<AiChatException>().having((e) => e.message, 'message', AiChatApi.busy)));
    });
  });

  group('AiChatController', () {
    test('gửi: cắt khoảng trắng, thêm lượt user rồi lượt assistant', () async {
      final api = _FakeApi(_ok);
      final chat = AiChatController(api: api);
      await chat.send('  hỏi  ');
      expect(chat.turns.map((t) => (t.role, t.text)), [('user', 'hỏi'), ('assistant', 'trả lời')]);
      expect(chat.sending, isFalse);
      expect(api.sent.single.single.text, 'hỏi');
    });

    test('chuỗi rỗng và gửi chồng thì bỏ qua', () async {
      final wait = Completer<AiReply>();
      final api = _FakeApi((_) => wait.future);
      final chat = AiChatController(api: api);
      await chat.send('   ');
      final first = chat.send('a');
      expect(chat.sending, isTrue);
      await chat.send('b');
      wait.complete(const AiReply(reply: 'x'));
      await first;
      expect(api.sent, hasLength(1));
      expect(chat.turns.map((t) => t.text), ['a', 'x']);
    });

    test('hỏng thì gắn lỗi vào lượt user; thử lại thì gửi lại đúng lượt đó', () async {
      var fail = true;
      final api = _FakeApi((_) async {
        if (fail) throw const AiChatException(AiChatApi.busy);
        return const AiReply(reply: 'ok');
      });
      final chat = AiChatController(api: api);
      await chat.send('q');
      expect(chat.turns.single.error, AiChatApi.busy);
      expect(chat.canRetry, isTrue);

      fail = false;
      await chat.retry();
      expect(chat.turns.map((t) => (t.text, t.error)), [('q', null), ('ok', null)]);
      expect(chat.canRetry, isFalse);
      expect(api.sent.last.map((t) => t.text), ['q']);
    });

    test('lượt hỏng không vào body của câu sau', () async {
      var fail = true;
      final api = _FakeApi((_) async {
        if (fail) throw const AiChatException(AiChatApi.busy);
        return const AiReply(reply: 'ok');
      });
      final chat = AiChatController(api: api);
      await chat.send('hỏng');
      fail = false;
      await chat.send('mới');
      expect(api.sent.last.map((t) => t.text), ['mới']);
      expect(chat.canRetry, isFalse, reason: 'chỉ lượt cuối mới thử lại được');
    });

    test('gửi tối đa 20 lượt gần nhất, lượt cuối là câu hỏi', () async {
      final api = _FakeApi(_ok);
      final chat = AiChatController(api: api);
      for (var i = 0; i < 15; i++) {
        await chat.send('q$i');
      }
      final body = api.sent.last;
      expect(body, hasLength(AiChatController.maxTurns));
      expect(body.last.text, 'q14');
      expect(body.last.role, 'user');
    });

    test('clear() lúc đang chờ thì câu trả lời muộn bị bỏ', () async {
      final wait = Completer<AiReply>();
      final chat = AiChatController(api: _FakeApi((_) => wait.future));
      final pending = chat.send('q');
      chat.clear();
      wait.complete(const AiReply(reply: 'muộn'));
      await pending;
      expect(chat.turns, isEmpty);
      expect(chat.sending, isFalse);
    });

    test('đăng xuất xoá hội thoại của aiChat', () async {
      // Không có Supabase: api thật báo hết phiên, để lại một lượt user hỏng.
      await aiChat.send('q');
      expect(aiChat.turns, hasLength(1));
      onSignedOut();
      expect(aiChat.turns, isEmpty);
    });
  });

  group('S28', () {
    test('aiRichText: **đậm** và gạch đầu dòng', () {
      final spans = aiRichText('- **Không** dùng\n* thuốc').children!.cast<TextSpan>();
      expect(spans.map((s) => s.text), ['• ', 'Không', ' dùng\n• thuốc']);
      expect(spans.elementAt(1).style?.fontWeight, FontWeight.w600);
      expect(spans.first.style?.fontWeight, isNull);
    });

    testWidgets('câu trả lời HIGH: nhãn đỏ, nguồn, chip dược sĩ; lỗi có nút thử lại',
        (tester) async {
      GoogleFonts.config.allowRuntimeFetching = false;
      var fail = false;
      final chat = AiChatController(
        api: _FakeApi((_) async {
          if (fail) throw const AiChatException(AiChatApi.tooMany);
          return const AiReply(
            reply: 'Bác **không nên** dùng.',
            risk: 'HIGH',
            citations: [AiCitation('monograph', 'm1', 'Chuyên luận Amoxicilin')],
            askPharmacist: true,
          );
        }),
      );
      await tester.pumpWidget(MaterialApp(home: S28(chat: chat)));

      await tester.enterText(find.byType(TextField), 'Amoxicillin?');
      await tester.tap(find.byKey(const Key('s28-send')));
      await tester.pumpAndSettle();

      expect(find.text('Amoxicillin?'), findsOneWidget);
      expect(find.text('NGUY CƠ CAO'), findsOneWidget);
      expect(find.text('NGUỒN · Chuyên luận Amoxicilin'), findsOneWidget);
      expect(find.text('Gặp dược sĩ'), findsOneWidget);

      fail = true;
      await tester.enterText(find.byType(TextField), 'lần hai');
      await tester.tap(find.byKey(const Key('s28-send')));
      await tester.pumpAndSettle();
      expect(find.text(AiChatApi.tooMany), findsOneWidget);
      expect(find.text('Thử lại'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('S28 giọng nói', () {
    testWidgets('chữ nói đổ vào ô nhập sau chữ đã gõ; bấm lại mic thì dừng; gửi như gõ tay',
        (tester) async {
      GoogleFonts.config.allowRuntimeFetching = false;
      final api = _FakeApi(_ok);
      final voice = _FakeVoice();
      await tester.pumpWidget(MaterialApp(home: S28(chat: AiChatController(api: api), voice: voice)));

      await tester.enterText(find.byType(TextField), 'Cho hỏi');
      await tester.tap(find.byKey(const Key('s28-mic')));
      await tester.pump();
      expect(find.text('Đang nghe… nói xong bấm lại nút mic.'), findsOneWidget);

      voice.say('Amoxicillin');
      await tester.pump();
      voice.say('Amoxicillin có dùng được không');
      await tester.pump();
      expect(find.text('Cho hỏi Amoxicillin có dùng được không'), findsOneWidget);

      await tester.tap(find.byKey(const Key('s28-mic')));
      await tester.pump();
      expect(voice.stops, 1);
      expect(find.text('Đang nghe… nói xong bấm lại nút mic.'), findsNothing);
      expect(api.sent, isEmpty, reason: 'giọng nói không tự gửi');

      await tester.tap(find.byKey(const Key('s28-send')));
      await tester.pumpAndSettle();
      expect(api.sent.single.single.text, 'Cho hỏi Amoxicillin có dùng được không');
    });

    testWidgets('bấm gửi lúc đang nghe thì dừng mic rồi gửi', (tester) async {
      GoogleFonts.config.allowRuntimeFetching = false;
      final api = _FakeApi(_ok);
      final voice = _FakeVoice();
      await tester.pumpWidget(MaterialApp(home: S28(chat: AiChatController(api: api), voice: voice)));

      await tester.tap(find.byKey(const Key('s28-mic')));
      await tester.pump();
      voice.say('Paracetamol uống mấy viên');
      await tester.pump();
      await tester.tap(find.byKey(const Key('s28-send')));
      await tester.pumpAndSettle();

      expect(voice.stops, 1);
      expect(api.sent.single.single.text, 'Paracetamol uống mấy viên');
      expect(find.text('Đang nghe… nói xong bấm lại nút mic.'), findsNothing);
    });

    testWidgets('không có micro / bị từ chối quyền thì báo lỗi, không kẹt ở trạng thái nghe',
        (tester) async {
      GoogleFonts.config.allowRuntimeFetching = false;
      await tester.pumpWidget(MaterialApp(
          home: S28(chat: AiChatController(api: _FakeApi(_ok)), voice: _FakeVoice(available: false))));

      await tester.tap(find.byKey(const Key('s28-mic')));
      await tester.pump();

      expect(find.textContaining('Không dùng được micro'), findsOneWidget);
      expect(find.text('Đang nghe… nói xong bấm lại nút mic.'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });
}
