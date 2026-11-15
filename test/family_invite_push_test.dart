import 'package:drfamilyoi_mobile_pharmacist/features/auth/push_notification_service.dart';
import 'package:drfamilyoi_mobile_pharmacist/features/family/family_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  test('báo người được mời: đúng endpoint, kèm token của người mời', () async {
    late http.Request sent;
    await notifyInvitee('11111111-2222-3333-4444-555555555555',
        token: 'tok',
        baseUrl: 'https://be.test/',
        client: MockClient((req) async {
          sent = req;
          return http.Response('{"sent": true}', 202);
        }));
    expect(sent.method, 'POST');
    expect(sent.url.toString(), 'https://be.test/family/invites/11111111-2222-3333-4444-555555555555/notify');
    expect(sent.headers['Authorization'], 'Bearer tok');
  });

  test('không phiên thì không gọi; lỗi mạng hay 5xx không bao giờ ném', () async {
    var called = false;
    await notifyInvitee('x', token: null, client: MockClient((_) async {
      called = true;
      return http.Response('', 202);
    }));
    expect(called, isFalse);
    await notifyInvitee('x', token: 'tok', client: MockClient((_) async => throw http.ClientException('offline')));
    await notifyInvitee('x', token: 'tok', client: MockClient((_) async => http.Response('', 502)));
  });

  test('push người thân quên thuốc: là push của máy chủ, không rơi sang màn báo thức', () {
    final data = {'type': missedDosePush, 'patientId': 'p', 'logId': 'l'};
    expect(serverPushPayload(data), 'MISSED_DOSE');
    expect(isServerPushPayload(serverPushPayload(data)), isTrue);
    expect(isBookingPush(missedDosePush), isFalse);
    // Không có người dùng/navigator trong test: mở S11 là no-op nhưng đã được xử lý (true),
    // nên MedicationTasks._onNotificationTap không đi tiếp tới S25.
    expect(openServerPush('MISSED_DOSE'), isTrue);
    expect(openServerPush('dose_12'), isFalse);
  });

  test('DFOI-361 "Đã uống ___": push của máy chủ, mở như quên thuốc, không rơi sang màn báo thức', () {
    final data = {'type': doseTakenPush, 'patientId': 'p', 'scheduleId': 's', 'logId': 'l', 'recipientId': 'c'};
    expect(serverPushPayload(data), 'DOSE_TAKEN');
    expect(isServerPushPayload(serverPushPayload(data)), isTrue);
    expect(isBookingPush(doseTakenPush), isFalse);
    expect(openServerPush('DOSE_TAKEN'), isTrue);
  });

  test('push đổi giá cũ (đã bỏ ở 106) chỉ mở app, không rơi vào chuông thuốc', () {
    for (final t in ['FEE_CHANGE_APPROVED', 'FEE_CHANGE_REJECTED']) {
      expect(isServerPushPayload(serverPushPayload({'type': t})), isTrue);
      expect(openServerPush(t), isTrue);
    }
  });
}
