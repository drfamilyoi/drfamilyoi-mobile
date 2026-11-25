import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:internet_connection_checker/internet_connection_checker.dart';
import 'package:sentry_flutter/sentry_flutter.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'core/observability/sentry_setup.dart';
import 'features/auth/auth_service.dart' as auth;
import 'features/auth/session_guard.dart';
import 'features/auth/timeout_client.dart';
import 'features/auth/onboarding_preferences.dart';
import 'features/auth/push_notification_service.dart';
import 'features/notifications/inbox.dart' show InboxRepo;
import 'features/rx/medication_tasks.dart';
import 'features/family/invite_deep_link.dart' show listenForInviteLinks;
import 'mode_switch.dart';
import 'pharmacist/data/backend.dart';
import 'pharmacist/data/session.dart' show Auth;
import 'prototype/app.dart';
import 'features/consultation/consultation_routing.dart';
import 'features/consultation/consultation_runtime.dart';

Future<void> main() async {
  // DFOI-449: Sentry only when the build has a DSN (--dart-define-from-file=env.json).
  if (sentryDsn.isEmpty) return _appMain();
  await SentryFlutter.init(configureSentry, appRunner: _appMain);
}

Future<void> _appMain() async {
  // Local setup: copy env.json.example to env.json, replace its three
  // placeholders, then run with --dart-define-from-file=env.json.
  // SUPABASE_URL is the project API endpoint. SUPABASE_ANON_KEY is the
  // client-safe publishable/anon key; never paste a service-role key here.
  const supabaseUrl = String.fromEnvironment('SUPABASE_URL');
  const supabaseAnonKey = String.fromEnvironment('SUPABASE_ANON_KEY');

  WidgetsFlutterBinding.ensureInitialized();
  await MedicationTasks.init();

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
      // DFOI-388: phiên bị thu hồi ở máy khác thì đăng xuất ngay — xem session_guard.dart.
      httpClient: SessionGuardClient(SentryHttpClient(client: TimeoutClient())),
    );
    auth.supabaseReady = true;
    // Một client, hai nửa app. Backend.ready là cờ tương đương của phía dược
    // sĩ; không bật thì mọi màn p* rơi về dữ liệu mẫu và không ai biết vì sao.
    Backend.ready = true;
    if (sentryDsn.isNotEmpty) bindSentryUser();
    // Phiên dược sĩ tự cập nhật sau OAuth redirect và khi token hết hạn.
    Auth.listen();
    // Phiên mất ở đâu thì cả app cũng về s02 — xem mode_switch.dart.
    listenForSignOut();
    // DFOI-421. Giữ trước mọi `await`: supabase_flutter nghe cùng uriLinkStream từ
    // Supabase.initialize, link mở app lúc cold start phát một lần và không phát lại.
    listenForInviteLinks();
    SessionGuardClient.onRevoked = onSessionRevoked;
    listenForConsultationReconnect();
    consultationAttention.start(Backend.auth.onAuthStateChange);
    debugPrint('Supabase: $supabaseUrl');
    if (firebaseReady && auth.isSignedIn) await registerPushToken();
    // DFOI-361: số trên chuông theo kịp khi app quay lại trước mặt.
    AppLifecycleListener(onResume: InboxRepo.refreshUnread);
    // Chuông thuốc trên máy theo kịp lịch trên Supabase (sửa ở máy khác, thuốc đã xoá,
    // chuông hẹn trước bản lặp hằng ngày).
    if (auth.isSignedIn) MedicationTasks.resyncAlarms().ignore();
  } else {
    debugPrint(
      'Supabase: NOT configured — mockup mode. '
      'Run with --dart-define-from-file=env.json',
    );
  }

  // Tài khoản dược sĩ mở lại app là vào thẳng chế độ dược sĩ: splash S01
  // gọi goHome(), goHome() phân giải trạng thái rồi quyết định — xem
  // mode_switch.dart.
  // Resolve the device flag before the first Flutter frame, not after a route transition.
  final introductionCompleted = await OnboardingPreferences.completed();
  runApp(SentryWidget(child: DrFamilyOiApp(
    introductionCompleted: introductionCompleted,
    connectionChecker: kIsWeb ? null : InternetConnectionChecker(),
  )));

  final launchDetails = await FlutterLocalNotificationsPlugin().getNotificationAppLaunchDetails();
  final payload = launchDetails?.notificationResponse?.payload ?? '';
  if ((launchDetails?.didNotificationLaunchApp ?? false) && payload.startsWith(consultationPayloadPrefix)) {
    final data = decodeConsultationPayload(payload);
    if (data != null) consultationRouter.receive(data, open: true);
    return;
  }
  // App killed, opened from a local notification of a server push (incoming call — tapped or full-screen on the
  // lock screen, DFOI-362 — consultation request, booking, broadcast...): route by type once the splash is done.
  // Only a medication payload may open the alarm screen S25; an unknown type opens the notification center.
  if ((launchDetails?.didNotificationLaunchApp ?? false) && !isMedicationTapPayload(payload)) {
    openServerPush(payload);
    return;
  }
  if ((launchDetails?.didNotificationLaunchApp ?? false)) {
    var drugName = 'Thuốc đã đặt';
    if (payload.contains('__')) {
      final parts = payload.split('__');
      if (parts.length > 1 && parts[1].isNotEmpty) {
        drugName = Uri.decodeComponent(parts[1]);
      }
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      // Medication reminders are patient-only: never over the pharmacist mode.
      if (!pharmacistAccountActive) MedicationTasks.openS25Screen(drugName, payload);
    });
  }
}
