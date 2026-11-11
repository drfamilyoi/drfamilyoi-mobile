import 'package:drfamilyoi_mobile_pharmacist/features/consultation/call/call_models.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/consultation_api.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('busy and unreachable name the callee', () {
    expect(ConsultationApi.explainStart(409, 'callee busy PHARMACIST'),
        'Dược sĩ đang bận hoặc không khả dụng, vui lòng gọi lại sau.');
    expect(ConsultationApi.explainStart(409, 'callee busy PATIENT'),
        'Bệnh nhân đang bận hoặc không khả dụng, vui lòng gọi lại sau.');
    expect(ConsultationApi.explainStart(422, 'callee unreachable PATIENT'),
        'Bệnh nhân đang bận hoặc không khả dụng, vui lòng gọi lại sau.');
    expect(ConsultationApi.explainStart(422, 'callee unreachable'),
        'Dược sĩ đang bận hoặc không khả dụng, vui lòng gọi lại sau.');
  });

  test('other errors keep their messages', () {
    expect(ConsultationApi.explainStart(409, 'a call is already in progress'),
        'Phiên này đang có một cuộc gọi khác. Thử lại sau ít phút.');
    expect(ConsultationApi.explainStart(403, 'session is not active'), 'Chỉ gọi được khi phiên tư vấn đang diễn ra.');
  });

  test('message helper', () {
    expect(calleeBusyMessage(calleeIsPatient: true), 'Bệnh nhân đang bận hoặc không khả dụng, vui lòng gọi lại sau.');
  });
}
