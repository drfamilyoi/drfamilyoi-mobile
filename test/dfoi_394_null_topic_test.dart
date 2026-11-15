// DFOI-394: phiên ghép nhanh (103 plan_call_accept) có topic = null — mọi màn đọc phiên phải chịu được.
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/booking_api.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/consultation_models.dart';
import 'package:flutter_test/flutter_test.dart';

/// Đúng dạng dfoi_consultation.session_dto trả cho phiên 45674e56 trên live (11/11/2026).
Map<String, dynamic> planSession({Object? topic}) => {
      'id': '45674e56-7120-48fd-8344-3e2a59af8768',
      'patientId': 'p1',
      'pharmacistId': 'ph1',
      'patientName': 'Bệnh nhân',
      'pharmacistName': 'DS An',
      'topic': topic,
      'requestNote': null,
      'status': 'ACTIVE',
      'createdAt': '2026-11-11T16:41:55Z',
      'expiresAt': '2026-11-11T16:56:55Z',
      'acceptedAt': '2026-11-11T16:41:55Z',
      'endedAt': null,
      'endedBy': null,
      'cancelledBy': null,
    };

void main() {
  test('phiên ghép nhanh topic null → đọc được, hiện "Tư vấn theo gói"', () {
    final s = ConsultationSession.fromJson(planSession());
    expect(s.topic, planTopicFallback);
    expect(s.status, ConsultationStatus.active);
  });

  test('topic rỗng cũng dùng nhãn thay thế; topic thật giữ nguyên', () {
    expect(ConsultationSession.fromJson(planSession(topic: '  ')).topic, planTopicFallback);
    expect(ConsultationSession.fromJson(planSession(topic: 'Huyết áp')).topic, 'Huyết áp');
  });

  test('một phiên topic null không làm hỏng cả danh sách', () {
    final list = [planSession(), planSession(topic: 'Huyết áp')..['id'] = 'x2']
        .map(ConsultationSession.fromJson)
        .toList();
    expect(list.map((s) => s.topic), [planTopicFallback, 'Huyết áp']);
  });

  test('yêu cầu chờ và lịch hẹn cũng chịu được topic null', () {
    final p = ConsultationPendingRequest.fromJson({
      'id': 'r1', 'patientId': 'p1', 'patientName': 'A', 'topic': null, 'requestNote': null,
      'createdAt': '2026-11-11T16:41:55Z', 'expiresAt': '2026-11-11T16:56:55Z', 'waitingSeconds': 3,
    });
    expect(p.topic, planTopicFallback);
    final b = Booking.fromJson({
      'id': 'b1', 'role': 'PATIENT', 'patientId': 'p1', 'pharmacistId': 'ph1', 'topic': null,
      'status': 'CONFIRMED', 'startsAt': '2026-11-13T03:00:00Z', 'endsAt': '2026-11-13T03:30:00Z',
      'createdAt': '2026-11-12T03:00:00Z', 'expiresAt': '2026-11-13T03:00:00Z', 'canJoin': false,
    });
    expect(b.topic, planTopicFallback);
  });
}
