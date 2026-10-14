import 'package:drfamilyoi_mobile_pharmacist/features/auth/push_notification_service.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/consultation_chat_controller.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/consultation/consultation_routing.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('message push is silent only for the chat that is on screen', () {
    const session = '11111111-1111-4111-8111-111111111111';
    Map<String, dynamic> push(String type, String role) => {
          'type': type,
          'session_id': session,
          'event_id': '22222222-2222-4222-8222-222222222222',
          'recipient_role': role,
        };
    expect(chatOnScreen(push('CONSULTATION_MESSAGE', 'PATIENT')), isFalse);
    ConsultationChatController.onScreen.add('$session|${ConsultationRole.patient}');
    addTearDown(ConsultationChatController.onScreen.clear);
    expect(chatOnScreen(push('CONSULTATION_MESSAGE', 'PATIENT')), isTrue);
    expect(chatOnScreen(push('CONSULTATION_MESSAGE', 'PHARMACIST')), isFalse);
    expect(chatOnScreen(push('CONSULTATION_STATE', 'PATIENT')), isFalse);
  });
}
