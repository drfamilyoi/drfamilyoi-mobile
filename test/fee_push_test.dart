import 'package:flutter_test/flutter_test.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/auth/push_notification_service.dart';

void main() {
  test('fee decision pushes are server pushes with their own payload', () {
    expect(serverPushPayload({'type': 'FEE_CHANGE_APPROVED', 'requestId': 'r1'}), 'FEE_CHANGE_APPROVED');
    expect(isServerPushPayload('FEE_CHANGE_REJECTED'), isTrue);
  });
}
