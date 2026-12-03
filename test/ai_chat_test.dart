import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:drfamilyoi_mobile_pharmacist/features/ai/ai_chat_api.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/ai/ai_chat_controller.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/ai/voice_input.dart';
import 'package:drfamilyoi_mobile_pharmacist/mode_switch.dart' show onSignedOut;
import 'package:drfamilyoi_mobile_pharmacist/prototype/design.dart' show T;
import 'package:drfamilyoi_mobile_pharmacist/prototype/screens/screens_ai.dart';
import 'package:drfamilyoi_mobile_pharmacist/prototype_v2/today.dart' show showAssistant;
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
  final routes = <bool>[];
  @override
  Future<AiReply> send(List<AiTurn> turns, {bool fallback = false}) {
    sent.add(List.of(turns));
    routes.add(fallback);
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
  void Function(double level)? _level;
  var stops = 0;

  void say(String words) => _words!(words);
  void loud(double level) => _level!(level);

  @override
  Future<bool> start({
    required void Function(String words) onWords,
    required void Function() onDone,
    void Function(double level)? onLevel,
  }) async {
    if (!available) return false;
    _words = onWords;
    _done = onDone;
    _level = onLevel;
    return true;
  }

  @override
  Future<void> stop() async {
    stops++;
    _done?.call();
  }
}

void main() {
  testWidgets('Hỏi trợ lý mở màn riêng, gợi ý điền câu hỏi, quay lại màn trước', (tester) async {
    GoogleFonts.config.allowRuntimeFetching = false;
    final api = _FakeApi(_ok);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: Builder(
        builder: (context) => TextButton(
          onPressed: () => showAssistant(context),
          child: const Text('Hỏi trợ lý'),
        ),
      )),
      routes: {'s28': (_) => S28(chat: AiChatController(api: api))},
    ));
    await tester.tap(find.text('Hỏi trợ lý'));
    await tester.pumpAndSettle();
    expect(ModalRoute.of(tester.element(find.byType(S28)))?.settings.name, 's28');
    expect(find.byType(BottomSheet), findsNothing);
    expect(find.text('Hỏi trợ lý'), findsNothing);

    const question = 'Thuốc này có tác dụng phụ gì?';
    await tester.tap(find.text(question));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(find.byType(TextField)).controller?.text, question);
    expect(api.sent, isEmpty);

    await tester.tap(find.byTooltip('Quay lại'));
    await tester.pumpAndSettle();
    expect(find.text('Hỏi trợ lý'), findsOneWidget);
  });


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

    test('502 → reroute; fallback gửi X-AI-Route, mặc định thì không', () async {
      final headers = <Map<String, String>>[];
      final api = _api(MockClient((req) async {
        headers.add(req.headers);
        return _json({'error': 'assistant unavailable'}, 502);
      }));
      await expectLater(api.send(_q), throwsA(isA<AiChatException>().having((e) => e.reroute, 'reroute', isTrue)));
      await expectLater(api.send(_q, fallback: true), throwsA(isA<AiChatException>()));
      expect(headers.first.containsKey('X-AI-Route'), isFalse);
      expect(headers.last['X-AI-Route'], 'fallback');
    });

    test('lỗi khác 502 không reroute', () async {
      final api = _api(MockClient((_) async => _json({'error': 'x'}, 500)));
      await expectLater(api.send(_q), throwsA(isA<AiChatException>().having((e) => e.reroute, 'reroute', isFalse)));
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

    test('502 thì gửi lại một lần qua đường khác, báo "đang thử lại", rồi nhận câu trả lời', () async {
      var calls = 0;
      final retrying = <bool>[];
      final api = _FakeApi((turns) async {
        if (calls++ == 0) throw const AiChatException(AiChatApi.busy, reroute: true);
        return const AiReply(reply: 'ok');
      });
      final chat = AiChatController(api: api);
      chat.addListener(() => retrying.add(chat.rerouting));
      await chat.send('q');
      expect(chat.turns.map((t) => (t.text, t.error)), [('q', null), ('ok', null)]);
      expect(api.routes, [false, true]);
      expect(api.sent.first, api.sent.last);
      expect(retrying, contains(true));
      expect(chat.rerouting, isFalse);
    });

    test('gửi lại cũng hỏng thì lỗi gắn vào lượt user, chỉ thử lại một lần', () async {
      final api = _FakeApi((_) async => throw const AiChatException(AiChatApi.busy, reroute: true));
      final chat = AiChatController(api: api);
      await chat.send('q');
      expect(chat.turns.single.error, AiChatApi.busy);
      expect(api.routes, [false, true]);
      expect(chat.rerouting, isFalse);
    });

    test('lỗi không reroute (vd. hết phiên) thì không gửi lại', () async {
      final api = _FakeApi((_) async => throw const AiChatException(AiChatApi.expired));
      final chat = AiChatController(api: api);
      await chat.send('q');
      expect(api.routes, [false]);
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

    test('aiRichText reveal: cắt theo chữ hiển thị, không lộ **', () {
      String shown(double r) =>
          aiRichText('ab **cd** ef', reveal: r).children!.cast<TextSpan>().map((s) => s.text).join();
      // 8 ký tự hiển thị: 'ab cd ef'.
      expect(shown(0), '');
      expect(shown(0.5), 'ab c');
      expect(shown(1), 'ab cd ef');
      final half = aiRichText('ab **cd** ef', reveal: 0.5).children!.cast<TextSpan>();
      expect(half.last.style?.fontWeight, FontWeight.w600);
    });

    testWidgets('502 thì S28 hiện "Đang thử lại qua đường truyền khác…" trong lúc gửi lại', (tester) async {
      final second = Completer<AiReply>();
      var calls = 0;
      final chat = AiChatController(api: _FakeApi((_) {
        if (calls++ == 0) return Future.error(const AiChatException(AiChatApi.busy, reroute: true));
        return second.future;
      }));
      GoogleFonts.config.allowRuntimeFetching = false;

      await tester.pumpWidget(MaterialApp(home: S28(chat: chat)));
      await tester.enterText(find.byType(TextField), 'Amoxicilin?');
      await tester.pump();
      await tester.tap(find.byKey(const Key('s28-send')));
      await tester.pump();
      await tester.pump();
      expect(find.text(AiChatApi.rerouting), findsOneWidget);
      expect(find.text('Đang tra dữ liệu thuốc…'), findsNothing);

      second.complete(const AiReply(reply: 'ok'));
      await tester.pumpAndSettle();
      expect(find.text(AiChatApi.rerouting), findsNothing);
    });

    testWidgets('câu trả lời mới hiện dần, xong mới có nút đánh giá; chạm thì hiện hết', (tester) async {
      const answer = 'Amoxicilin là kháng sinh nhóm penicilin, uống sau ăn.';
      final chat = AiChatController(
        api: _FakeApi((_) async => const AiReply(reply: answer, risk: 'LOW')),
      );
      GoogleFonts.config.allowRuntimeFetching = false;

      await tester.pumpWidget(MaterialApp(home: S28(chat: chat)));
      await tester.enterText(find.byType(TextField), 'Amoxicilin?');
      await tester.pump(); // có chữ thì nút gửi mới hiện
      await tester.tap(find.byKey(const Key('s28-send')));
      await tester.pump(); // gửi
      await tester.pump(); // trả lời về
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text(answer), findsNothing, reason: 'chưa hiện hết');
      expect(find.byTooltip('Chép câu trả lời'), findsNothing);

      await tester.tap(find.textContaining('Amox').last); // đầu câu trả lời đang hiện
      await tester.pump();
      expect(find.text(answer), findsOneWidget);
      expect(find.byTooltip('Chép câu trả lời'), findsOneWidget);
      expect(chat.isTyping(chat.turns.last), isFalse);
      await tester.pumpAndSettle();
    });

    testWidgets('câu trả lời HIGH: nền trung tính, nhãn cảnh báo, nguồn và nút dược sĩ',
        (tester) async {
      GoogleFonts.config.allowRuntimeFetching = false;
      // Màn cao như điện thoại thật: câu hỏi và câu trả lời cùng nằm trong khung.
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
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
      await tester.pump(); // có chữ thì nút gửi mới hiện
      await tester.tap(find.byKey(const Key('s28-send')));
      await tester.pumpAndSettle();

      expect(find.descendant(of: find.byType(ListView), matching: find.text('Amoxicillin?')), findsOneWidget);
      // Câu hỏi đầu thành tên phiên ở header.
      expect(tester.widget<Text>(find.byKey(const Key('s28-title'))).data, 'Amoxicillin?');
      final riskLabel = find.text('Nguy cơ cao');
      expect(riskLabel, findsOneWidget);
      final surfaces = tester.widgetList<Container>(
        find.ancestor(of: riskLabel, matching: find.byType(Container)),
      ).map((container) => container.decoration).whereType<BoxDecoration>();
      expect(surfaces.map((decoration) => decoration.color), containsAll([T.redTint, T.shell.withValues(alpha: .92)]));
      expect(find.text('Nguồn: Chuyên luận Amoxicilin'), findsOneWidget);
      expect(find.text('Gặp dược sĩ'), findsOneWidget);

      fail = true;
      await tester.enterText(find.byType(TextField), 'lần hai');
      await tester.pump();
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
      expect(find.text('Đang nghe… nói xong bấm sóng âm để dừng.'), findsOneWidget);

      voice.say('Amoxicillin');
      await tester.pump();
      voice.say('Amoxicillin có dùng được không');
      await tester.pump();
      expect(find.text('Cho hỏi Amoxicillin có dùng được không'), findsOneWidget);

      await tester.tap(find.byKey(const Key('s28-mic')));
      await tester.pump();
      expect(voice.stops, 1);
      expect(find.text('Đang nghe… nói xong bấm sóng âm để dừng.'), findsNothing);
      expect(api.sent, isEmpty, reason: 'giọng nói không tự gửi');

      await tester.tap(find.byKey(const Key('s28-send')));
      await tester.pumpAndSettle();
      expect(api.sent.single.single.text, 'Cho hỏi Amoxicillin có dùng được không');
    });

    testWidgets('một nút đổi vai: ô trống là mic, đang nghe là sóng âm, có chữ là gửi', (tester) async {
      GoogleFonts.config.allowRuntimeFetching = false;
      final voice = _FakeVoice();
      await tester.pumpWidget(MaterialApp(home: S28(chat: AiChatController(api: _FakeApi(_ok)), voice: voice)));
      final mic = find.byKey(const Key('s28-mic'));
      final send = find.byKey(const Key('s28-send'));
      final wave = find.byKey(const Key('s28-mic-wave'));

      expect(mic, findsOneWidget);
      expect(send, findsNothing);

      await tester.tap(mic);
      await tester.pump();
      voice.say('Paracetamol');
      await tester.pump();
      expect(wave, findsOneWidget);
      expect(send, findsNothing, reason: 'đang nghe thì chỉ có nút dừng');

      await tester.tap(mic);
      await tester.pump();
      expect(wave, findsNothing);
      expect(send, findsOneWidget);
      expect(mic, findsOneWidget, reason: 'mic nhỏ trong ô để nói lại');

      await tester.enterText(find.byType(TextField), '  ');
      await tester.pump();
      expect(send, findsNothing);
      expect(mic, findsOneWidget);
    });

    testWidgets('gửi bằng phím Enter lúc đang nghe thì dừng mic rồi gửi', (tester) async {
      GoogleFonts.config.allowRuntimeFetching = false;
      final api = _FakeApi(_ok);
      final voice = _FakeVoice();
      await tester.pumpWidget(MaterialApp(home: S28(chat: AiChatController(api: api), voice: voice)));

      await tester.showKeyboard(find.byType(TextField));
      await tester.tap(find.byKey(const Key('s28-mic')));
      await tester.pump();
      voice.say('Paracetamol uống mấy viên');
      await tester.pump();
      await tester.testTextInput.receiveAction(TextInputAction.send);
      await tester.pumpAndSettle();

      expect(voice.stops, 1);
      expect(api.sent.single.single.text, 'Paracetamol uống mấy viên');
      expect(find.text('Đang nghe… nói xong bấm sóng âm để dừng.'), findsNothing);
    });

    testWidgets('nói lại khi chưa gửi thì thay lượt nói cũ, giữ chữ đã gõ', (tester) async {
      GoogleFonts.config.allowRuntimeFetching = false;
      final voice = _FakeVoice();
      await tester.pumpWidget(MaterialApp(home: S28(chat: AiChatController(api: _FakeApi(_ok)), voice: voice)));
      final mic = find.byKey(const Key('s28-mic'));
      String text() => tester.widget<TextField>(find.byType(TextField)).controller!.text;

      await tester.enterText(find.byType(TextField), 'Cho hỏi');
      await tester.tap(mic);
      await tester.pump();
      voice.say('Amoxicilin');
      await tester.tap(mic);
      await tester.pump();
      expect(text(), 'Cho hỏi Amoxicilin');

      await tester.tap(mic);
      await tester.pump();
      expect(text(), 'Cho hỏi', reason: 'bấm mic là xoá lượt nói cũ ngay');
      voice.say('Paracetamol');
      await tester.tap(mic);
      await tester.pump();
      expect(text(), 'Cho hỏi Paracetamol');

      // Sửa tay sau khi nói thì lượt nói tiếp nối vào, không xoá chữ vừa sửa.
      await tester.enterText(find.byType(TextField), 'Cho hỏi Paracetamol 500mg');
      await tester.tap(mic);
      await tester.pump();
      voice.say('uống mấy viên');
      await tester.pump();
      expect(text(), 'Cho hỏi Paracetamol 500mg uống mấy viên');
    });

    testWidgets('đang nghe thì nút mic hiện sóng âm, vạch cao theo độ to giọng', (tester) async {
      GoogleFonts.config.allowRuntimeFetching = false;
      final voice = _FakeVoice();
      await tester.pumpWidget(MaterialApp(home: S28(chat: AiChatController(api: _FakeApi(_ok)), voice: voice)));
      final wave = find.byKey(const Key('s28-mic-wave'));
      double tallest() => tester
          .widgetList<AnimatedContainer>(find.descendant(of: wave, matching: find.byType(AnimatedContainer)))
          .map((c) => c.constraints!.maxHeight)
          .reduce(math.max);

      expect(wave, findsNothing);
      await tester.tap(find.byKey(const Key('s28-mic')));
      await tester.pump();
      expect(wave, findsOneWidget);
      final quiet = tallest();

      voice.loud(1);
      await tester.pump();
      expect(tallest(), greaterThan(quiet + 8));

      await tester.tap(find.byKey(const Key('s28-mic')));
      await tester.pumpAndSettle();
      expect(wave, findsNothing);
    });

    testWidgets('kết quả cuối đến sau khi gửi thì ô nhập vẫn trống', (tester) async {
      GoogleFonts.config.allowRuntimeFetching = false;
      final voice = _FakeVoice();
      await tester.pumpWidget(MaterialApp(home: S28(chat: AiChatController(api: _FakeApi(_ok)), voice: voice)));

      await tester.tap(find.byKey(const Key('s28-mic')));
      await tester.pump();
      voice.say('Paracetamol uống');
      await tester.pump();
      await tester.tap(find.byKey(const Key('s28-mic')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('s28-send')));
      // Kết quả cuối của SpeechToText có thể về muộn, sau khi đã gửi.
      voice.say('Paracetamol uống mấy viên');
      await tester.pumpAndSettle();

      expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, isEmpty);
    });

    testWidgets('không có micro / bị từ chối quyền thì báo lỗi, không kẹt ở trạng thái nghe',
        (tester) async {
      GoogleFonts.config.allowRuntimeFetching = false;
      await tester.pumpWidget(MaterialApp(
          home: S28(chat: AiChatController(api: _FakeApi(_ok)), voice: _FakeVoice(available: false))));

      await tester.tap(find.byKey(const Key('s28-mic')));
      await tester.pump();

      expect(find.textContaining('Không dùng được micro'), findsOneWidget);
      expect(find.text('Đang nghe… nói xong bấm sóng âm để dừng.'), findsNothing);
      expect(tester.takeException(), isNull);

      // Từ chối micro thì vẫn gõ chữ bình thường, không bị lỗi đeo theo.
      await tester.enterText(find.byType(TextField), 'Cho hỏi');
      await tester.pump();
      expect(find.textContaining('Không dùng được micro'), findsNothing);

      await tester.enterText(find.byType(TextField), '');
      await tester.tap(find.byKey(const Key('s28-mic')));
      await tester.pump();
      expect(find.textContaining('Không dùng được micro'), findsOneWidget, reason: 'bấm mic lại thì báo lại');
    });
  });
}
