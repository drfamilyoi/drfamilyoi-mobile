// Phòng tư vấn (065): client BE, vòng chat, biểu mẫu khiếu nại, payload push.
import 'dart:async';
import 'dart:convert';

import 'package:drfamilyoi_mobile_pharmacist/features/auth/push_notification_service.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/chat_poller.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/complaint_screen.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/consultation_api.dart';
import 'package:drfamilyoi_mobile_pharmacist/pharmacist/data/pharmacist_repo.dart' show complaintTopicCode;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

const sessionId = '10000000-0000-0000-0000-000000000001';
const patient = '00000000-0000-0000-0000-00000000000a';
const pharmacist = '00000000-0000-0000-0000-0000000000a1';

Map<String, dynamic> session(String status) => {
      'id': sessionId,
      'status': status,
      'topic': 'Tương tác thuốc',
      'requestNote': 'Đang uống Metformin',
      'patientId': patient,
      'pharmacistId': pharmacist,
      'patientName': 'Nguyễn Thị Lan',
      'pharmacistName': 'DS Hoàng Mai',
      'acceptedAt': '2026-10-12T02:00:00Z',
      'endedAt': status == 'COMPLETED' ? '2026-10-12T02:11:20Z' : null,
      'rating': null,
    };

Map<String, dynamic> message(String id, String from, String text, String at) =>
    {'id': id, 'sessionId': sessionId, 'senderId': from, 'content': text, 'createdAt': at};

http.Response json(Object body, [int status = 200]) =>
    http.Response.bytes(utf8.encode(jsonEncode(body)), status, headers: {'content-type': 'application/json'});

ConsultationApi api(MockClientHandler handler) =>
    ConsultationApi(client: MockClient(handler), baseUrl: 'https://be.test/', accessToken: () => 'tok');

void main() {
  test('thread reads the session, role and messages with the caller token', () async {
    late http.Request seen;
    final t = await api((r) async {
      seen = r;
      return json({
        'session': session('ACTIVE'),
        'role': 'PHARMACIST',
        'messages': [message('m1', patient, 'Chào dược sĩ', '2026-10-12T02:01:00Z')],
      });
    }).thread(sessionId, after: DateTime.utc(2026, 10, 12, 2));
    expect(seen.headers['Authorization'], 'Bearer tok');
    expect(seen.url.path, '/api/v1/consultations/$sessionId/messages');
    expect(seen.url.queryParameters['after'], '2026-10-12T02:00:00.000Z');
    expect(t.role, 'PHARMACIST');
    expect(t.session.patientName, 'Nguyễn Thị Lan');
    expect(t.session.active, isTrue);
    expect(t.messages.single.content, 'Chào dược sĩ');
  });

  test('server refusals become Vietnamese messages and keep their status', () async {
    Future<void> expectError(int status, String error, String shown) async {
      final f = api((_) async => json({'error': error}, status)).rate(sessionId, 5, null);
      await expectLater(
          f, throwsA(isA<ConsultationException>().having((e) => e.status, 'status', status).having((e) => e.message, 'message', shown)));
    }

    await expectError(409, 'PAY_001 consultation not completed', 'Chỉ đánh giá được sau khi phiên tư vấn kết thúc.');
    await expectError(409, 'already rated', 'Bạn đã đánh giá phiên này rồi.');
    await expectError(409, 'session not active', 'Phiên tư vấn đã kết thúc.');
    await expectError(403, 'only the patient rates a consultation', 'Bạn không có quyền với phiên tư vấn này.');
    await expectError(404, 'not found: session', 'Không tìm thấy phiên tư vấn.');
    await expectError(401, '', ConsultationApi.expired);
  });

  test('newMessageId is a v4 uuid', () {
    final re = RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$');
    for (var i = 0; i < 50; i++) {
      expect(newMessageId(), matches(re));
    }
  });

  group('ChatPoller', () {
    test('a sent message shows at once, then becomes the server copy; a retry reuses the id', () async {
      final sentIds = <String>[];
      var fail = true;
      final poller = ChatPoller(api((r) async {
        if (r.method == 'GET') {
          return json({'session': session('ACTIVE'), 'role': 'PATIENT', 'messages': []});
        }
        final body = jsonDecode(r.body) as Map<String, dynamic>;
        sentIds.add(body['id'] as String);
        if (fail) return json({'error': 'boom'}, 502);
        return json(message(body['id'] as String, patient, body['content'] as String, '2026-10-12T02:05:00Z'), 201);
      }), sessionId, interval: const Duration(hours: 1));
      await poller.start();
      expect(poller.canSend, isTrue);

      await poller.send('  Tôi lo về Amoxicillin  ');
      expect(poller.messages.single.state, SendState.failed);
      expect(poller.messages.single.content, 'Tôi lo về Amoxicillin');

      fail = false;
      await poller.send('', retryOf: poller.messages.single);
      expect(sentIds, hasLength(2));
      expect(sentIds[0], sentIds[1]); // cùng id: máy chủ không tạo tin thứ hai
      expect(poller.messages.single.state, SendState.sent);
      expect(poller.mine(poller.messages.single), isTrue);
      poller.dispose();
    });

    test('repeated reads never duplicate a message, and order is by time', () async {
      final poller = ChatPoller(api((r) async => json({
            'session': session('ACTIVE'),
            'role': 'PHARMACIST',
            'messages': [
              message('m2', pharmacist, 'Chào cô Lan', '2026-10-12T02:02:00Z'),
              message('m1', patient, 'Chào dược sĩ', '2026-10-12T02:01:00Z'),
            ],
          })), sessionId, interval: const Duration(hours: 1));
      await poller.start();
      await poller.refresh();
      await poller.refresh();
      expect(poller.messages.map((m) => m.id), ['m1', 'm2']);
      expect(poller.mine(poller.messages.last), isTrue);
      poller.dispose();
    });

    test('a completed session is read-only and a push for it reloads', () async {
      var reads = 0;
      final pushes = StreamController<String>.broadcast();
      final poller = ChatPoller(api((r) async {
        reads++;
        return json({'session': session(reads == 1 ? 'ACTIVE' : 'COMPLETED'), 'role': 'PATIENT', 'messages': []});
      }), sessionId, interval: const Duration(hours: 1), pushes: pushes.stream);
      await poller.start();
      expect(poller.canSend, isTrue);
      pushes.add('another-session');
      pushes.add(sessionId);
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);
      expect(reads, 2);
      expect(poller.canSend, isFalse);
      await poller.send('sau khi xong'); // không gửi gì
      expect(poller.messages, isEmpty);
      poller.dispose();
      await pushes.close();
    });

    test('a PENDING session keeps polling until it is accepted', () async {
      var reads = 0;
      final poller = ChatPoller(api((r) async {
        reads++;
        return json({'session': session(reads == 1 ? 'PENDING' : 'ACTIVE'), 'role': 'PATIENT', 'messages': []});
      }), sessionId, interval: const Duration(milliseconds: 10));
      await poller.start();
      await poller.start(); // lần hai không dựng thêm timer
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(reads, greaterThanOrEqualTo(2));
      expect(poller.canSend, isTrue);
      poller.dispose();
    });

    test('a COMPLETED session stops polling', () async {
      var reads = 0;
      final poller = ChatPoller(api((r) async {
        reads++;
        return json({'session': session('COMPLETED'), 'role': 'PATIENT', 'messages': []});
      }), sessionId, interval: const Duration(milliseconds: 10));
      await poller.start();
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(reads, 1);
      expect(poller.finished, isTrue);
      poller.dispose();
    });

    test('applySession makes the poller read-only and send reports why', () async {
      final poller = ChatPoller(api((r) async => json({'session': session('ACTIVE'), 'role': 'PATIENT', 'messages': []})),
          sessionId, interval: const Duration(hours: 1));
      await poller.start();
      expect(poller.canSend, isTrue);
      poller.applySession(ConsultSession.fromJson(session('COMPLETED')));
      expect(poller.canSend, isFalse);
      await poller.send('x');
      expect(poller.messages, isEmpty);
      expect(poller.error, isNotNull);
      poller.dispose();
    });
  });

  test('complaint form: category and at least 20 characters (AC3)', () {
    expect(complaintFormError(null, 'Dược sĩ trả lời chưa rõ ràng.'), 'Chọn loại khiếu nại.');
    expect(complaintFormError('PAYMENT', ' quá ngắn '), 'Mô tả vấn đề tối thiểu 20 ký tự.');
    expect(complaintFormError('PAYMENT', 'Bị trừ tiền hai lần khi mua gói.'), isNull);
    expect(complaintStatus('IN_PROGRESS'), 'Đang xử lý');
  });

  test('server pushes carry their session and are never taken for a dose alarm', () {
    final p = serverPushPayload({'type': consultMessagePush, 'sessionId': sessionId, 'role': 'PATIENT'});
    expect(p, '$consultMessagePush:$sessionId:PATIENT');
    expect(isServerPushPayload(p), isTrue);
    expect(isServerPushPayload(reportPush), isTrue);
    expect(isServerPushPayload(familyInvitePush), isTrue);
    expect(isServerPushPayload('dose_12'), isFalse);
    expect(isServerPushPayload(null), isFalse);
  });

  test('p43 topic labels map to server topic codes', () {
    expect(complaintTopicCode('Thanh toán'), 'PAYMENT');
    expect(complaintTopicCode('Kỹ thuật'), 'TECHNICAL');
    expect(complaintTopicCode('Lịch hẹn'), 'CONSULTATION');
    expect(complaintTopicCode('Tạm ngưng tài khoản'), 'OTHER');
  });
}
