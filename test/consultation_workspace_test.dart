// Phòng tư vấn (065): client BE, biểu mẫu khiếu nại, payload push. Chat của p19 ở
// consultation_pharmacist_chat_test.dart (bộ chat chung DFOI-239/240/241).
import 'dart:convert';

import 'package:drfamilyoi_mobile_pharmacist/features/auth/push_notification_service.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/complaint_screen.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/consultation_api.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/consultation_models.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/consultation_repository.dart';
import 'package:drfamilyoi_mobile_pharmacist/pharmacist/data/pharmacist_repo.dart' show complaintTopicCode;
import 'package:flutter/material.dart';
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

http.Response json(Object body, [int status = 200]) =>
    http.Response.bytes(utf8.encode(jsonEncode(body)), status, headers: {'content-type': 'application/json'});

ConsultationApi api(MockClientHandler handler) =>
    ConsultationApi(client: MockClient(handler), baseUrl: 'https://be.test/', accessToken: () => 'tok');

void main() {
  test('session finds a consultation of the caller through /mine, with its rating', () async {
    final seen = <String>[];
    final rated = {...session('COMPLETED'), 'rating': 4};
    final s = await api((r) async {
      seen.add('${r.url.path}?${r.url.query}');
      expect(r.headers['Authorization'], 'Bearer tok');
      return json(r.url.queryParameters['status'] == 'COMPLETED' ? [rated] : []);
    }).session(sessionId);
    expect(seen, ['/api/v1/consultations/mine?status=COMPLETED']);
    expect(s.rating, 4);
    expect(s.patientName, 'Nguyễn Thị Lan');

    final missing = api((r) async => json([])).session(sessionId);
    await expectLater(missing, throwsA(isA<ConsultationException>().having((e) => e.status, 'status', 404)));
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

  test('complaint attachments page through the shared chat history by nextAfter, oldest first', () async {
    final repo = _History();
    final all = await consultationHistory(repo, sessionId);
    expect(repo.cursors, ['0', '2']);
    expect(all.map((m) => m.id), ['m1', 'm2', 'm3']);
  });

  test('complaint form: category and at least 20 characters (AC3)', () {
    expect(complaintFormError(null, 'Dược sĩ trả lời chưa rõ ràng.'), 'Chọn loại khiếu nại.');
    expect(complaintFormError('PAYMENT', ' quá ngắn '), 'Mô tả vấn đề tối thiểu 20 ký tự.');
    expect(complaintFormError('PAYMENT', 'Bị trừ tiền hai lần khi mua gói.'), isNull);
    expect(complaintStatus('IN_PROGRESS'), 'Đang xử lý');
  });

  testWidgets('a complaint opened from a session preserves its link and shows the submitted reference', (t) async {
    final requests = <String>[];
    Map<String, dynamic>? sent;
    final complaintApi = api((request) async {
      requests.add('${request.method} ${request.url.path}');
      if (request.url.path.endsWith('/mine')) {
        return json({'error': 'offline'}, 503);
      }
      sent = jsonDecode(request.body) as Map<String, dynamic>;
      return json({
        'id': 'complaint',
        'reference': 'KN000001',
        'topic': sent!['topic'],
        'reason': sent!['reason'],
        'status': 'OPEN',
        'createdAt': '2026-10-12T02:12:00Z',
      }, 201);
    });
    await t.pumpWidget(MaterialApp(
      onGenerateRoute: (_) => MaterialPageRoute<void>(
        settings: const RouteSettings(arguments: sessionId),
        builder: (_) => S42(api: complaintApi),
      ),
    ));
    await t.pumpAndSettle();
    expect(find.text('Khiếu nại của tôi'), findsNothing);
    expect(find.text('Phiên đã được liên kết'), findsOneWidget);
    await t.enterText(find.byType(TextField), 'Tôi đã gặp sự cố trong phiên tư vấn.');
    await t.tap(find.widgetWithText(GestureDetector, 'Gửi khiếu nại').last);
    await t.pumpAndSettle();
    expect(sent?['sessionId'], sessionId);
    expect(requests, isNot(contains('GET /api/v1/reports')));
    expect(find.text('Mã khiếu nại: KN000001'), findsOneWidget);
  });

  test('server pushes carry their session and are never taken for a dose alarm', () {
    final p = serverPushPayload({'type': consultEndedPush, 'sessionId': sessionId, 'role': 'PATIENT'});
    expect(p, '$consultEndedPush:$sessionId:PATIENT');
    // CONSULT_MESSAGE của bản trước còn trên khay: vẫn là của máy chủ, không phải chuông thuốc.
    // Bệnh nhân bấm vào thì không mở gì (không có điều hướng nào để chạy trong test).
    expect(isServerPushPayload('$legacyConsultMessagePush:$sessionId:PATIENT'), isTrue);
    expect(isServerPushPayload('$legacyConsultMessagePush:$sessionId:PHARMACIST'), isTrue);
    expect(openServerPush('$legacyConsultMessagePush:$sessionId:PATIENT'), isTrue);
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

ConsultationMessage _m(String id, String sequence) => ConsultationMessage(
    id: id,
    sessionId: sessionId,
    senderId: patient,
    messageType: 'TEXT',
    content: id,
    sequence: sequence,
    createdAt: DateTime.utc(2026, 10, 12));

/// Hai trang: m2 về trước m1 trong trang đầu để thấy kết quả được xếp theo `sequence`.
class _History implements ConsultationChatRepository {
  final cursors = <String>[];
  @override
  String? get accountId => patient;
  @override
  Future<ConsultationMessagePage> messages(String id, {String after = '0'}) async {
    cursors.add(after);
    final detail = ConsultationDetail(
        ConsultationSession(
            id: sessionId,
            patientId: patient,
            pharmacistId: pharmacist,
            patientName: 'Lan',
            pharmacistName: 'DS',
            topic: 'T',
            status: ConsultationStatus.completed,
            createdAt: DateTime.utc(2026),
            expiresAt: DateTime.utc(2026)),
        DateTime.utc(2026));
    return after == '0'
        ? ConsultationMessagePage([_m('m2', '2'), _m('m1', '1')], '2', true, '3', detail)
        : ConsultationMessagePage([_m('m3', '3')], '3', false, '3', detail);
  }

  @override
  Future<ConsultationSendResult> sendMessage(String sessionId, String id, String content,
          {List<String> attachmentIds = const []}) =>
      throw UnimplementedError();
}
