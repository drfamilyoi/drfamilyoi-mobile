import 'package:drfamilyoi_mobile_pharmacist/features/consultation/call/call_notification.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

// DFOI-362: cuộc gọi chỉ đổ chuông khi người đang đăng nhập máy này đúng là người được gọi.
void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('chỉ reo cho đúng tài khoản đang đăng nhập; đăng xuất là thôi reo', () async {
    await setPushUser('u1');
    expect(await isForThisDevice({'calleeId': 'u1'}), isTrue);
    expect(await isForThisDevice({'calleeId': 'u2'}), isFalse); // máy đã đổi sang tài khoản khác

    await setPushUser(null); // đăng xuất, kể cả lúc mất mạng
    expect(await isForThisDevice({'calleeId': 'u1'}), isFalse);

    // Push của BE cũ không có calleeId: như trước 091.
    expect(await isForThisDevice({'callId': 'c1'}), isTrue);
  });
}
