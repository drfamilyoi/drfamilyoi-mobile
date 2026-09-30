import 'dart:async';
import 'dart:convert';

import 'package:drfamilyoi_mobile_pharmacist/features/ai/ai_chat_api.dart';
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

void main() {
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
}
