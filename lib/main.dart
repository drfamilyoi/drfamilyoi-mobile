import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'features/auth/auth_service.dart' as auth;
import 'features/auth/timeout_client.dart';
import 'features/auth/push_notification_service.dart';
import 'mode_switch.dart';
import 'pharmacist/data/backend.dart';
import 'pharmacist/data/session.dart' show Auth, PharmStage;
import 'prototype/app.dart';

Future<void> main() async {
  // Local setup: copy env.json.example to env.json, replace its three
  // placeholders, then run with --dart-define-from-file=env.json.
  // SUPABASE_URL is the project API endpoint. SUPABASE_ANON_KEY is the
  // client-safe publishable/anon key; never paste a service-role key here.
  const supabaseUrl = String.fromEnvironment('SUPABASE_URL');
  const supabaseAnonKey = String.fromEnvironment('SUPABASE_ANON_KEY');

  WidgetsFlutterBinding.ensureInitialized();

  // Firebase is optional during prototype and widget-test runs. On Android it
  // reads android/app/google-services.json through the Gradle plugin.
  var firebaseReady = false;
  try {
    await Firebase.initializeApp();
    await initNotificationChannel();
    firebaseReady = true;
  } catch (e) {
    debugPrint('Firebase: NOT configured — no google-services.json? ($e)');
  }

  if (supabaseUrl.isNotEmpty && supabaseAnonKey.isNotEmpty) {
    await Supabase.initialize(
      url: supabaseUrl,
      publishableKey: supabaseAnonKey,
      // Mất mạng thì báo lỗi sau 10s thay vì treo tới khi TCP bỏ cuộc.
      httpClient: TimeoutClient(),
    );
    auth.supabaseReady = true;
    // Một client, hai nửa app. Backend.ready là cờ tương đương của phía dược
    // sĩ; không bật thì mọi màn p* rơi về dữ liệu mẫu và không ai biết vì sao.
    Backend.ready = true;
    // Phiên dược sĩ tự cập nhật sau OAuth redirect và khi token hết hạn.
    Auth.listen();
    // Phiên mất ở đâu thì cả app cũng về s02 — xem mode_switch.dart.
    listenForSignOut();
    debugPrint('Supabase: $supabaseUrl');
    if (firebaseReady && auth.isSignedIn) await registerPushToken();
  } else {
    debugPrint(
      'Supabase: NOT configured — mockup mode. '
      'Run with --dart-define-from-file=env.json',
    );
  }

  // Vào thẳng chế độ dược sĩ chỉ khi cờ bật VÀ hồ sơ đã được duyệt. Cờ bật
  // nhưng đang chờ duyệt, bị từ chối, bị tạm ngưng, hoặc chưa đăng nhập đều
  // rơi về chế độ người dùng — dòng trong hồ sơ vẫn là đường vào, và không ai
  // bị thả vào một màn bị khoá ngay khi mở app.
  var openPharmacist = false;
  if (auth.supabaseReady && await lastModeWasPharmacist()) {
    try {
      // Auth.resolve() đi qua guard(), tức là mất mạng thì nó NÉM. Ở trong
      // main() một cú ném không bắt là app không mở được — mở app lúc offline
      // hoá ra lại là đường crash. Hỏng ở đây chỉ nên rơi về chế độ người dùng.
      final session = await Auth.resolve();
      if (session.stage == PharmStage.approved) {
        openPharmacist = true;
      } else {
        // Chỉ xoá cờ khi thật sự biết trạng thái là gì. Xoá ở nhánh lỗi thì
        // một lần mở app lúc mất mạng sẽ quên luôn chế độ dược sĩ của người ta.
        await rememberMode(pharmacist: false);
      }
    } catch (e) {
      debugPrint('Không phân giải được phiên dược sĩ, mở chế độ người dùng ($e)');
    }
  }

  // Đẩy chế độ dược sĩ LÊN TRÊN app người dùng chứ không thay nó: p36 phải còn
  // thứ để pop khi người dùng chuyển về. Đặt cờ chứ không đẩy ngay — splash
  // `s01` đẩy hộ sau khi nó đã dọn mình khỏi ngăn xếp; xem
  // `pharmacistRouteOnLaunch`.
  if (openPharmacist) pharmacistRouteOnLaunch = 'p11';

  runApp(const DrFamilyOiApp());
}
