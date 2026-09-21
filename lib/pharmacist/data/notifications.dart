// AC4 · Đăng ký FCM token sau khi đăng nhập, để nhận yêu cầu tư vấn và nhắc
// thanh toán.
//
// Android lấy cấu hình từ `android/app/google-services.json`; `main()` gọi
// `Firebase.initializeApp()`. iOS chưa đăng ký trong Firebase console nên
// `Firebase.apps` sẽ rỗng ở đó — mọi thứ dưới đây im lặng bỏ qua khi thiếu.
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';

import 'session.dart';

class Notifications {
  Notifications._();

  static bool get _firebaseReady => Firebase.apps.isNotEmpty;

  /// Xin quyền, lấy token, ghi vào `users.fcm_token`. Gọi sau mỗi lần đăng
  /// nhập thành công; token xoay vòng nên cũng nghe `onTokenRefresh`.
  static Future<void> register() async {
    if (!_firebaseReady) return;
    try {
      final messaging = FirebaseMessaging.instance;
      final settings = await messaging.requestPermission();
      if (settings.authorizationStatus == AuthorizationStatus.denied) return;

      final token = await messaging.getToken();
      if (token != null) await Auth.registerFcmToken(token);
      messaging.onTokenRefresh.listen(Auth.registerFcmToken);
    } catch (e) {
      // Thiếu quyền hay thiếu cấu hình không được phép chặn đăng nhập.
      debugPrint('FCM: $e');
    }
  }
}
