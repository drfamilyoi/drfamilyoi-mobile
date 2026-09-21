import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'features/auth/auth_service.dart' as auth;
import 'features/auth/timeout_client.dart';
import 'features/auth/push_notification_service.dart';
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
    debugPrint('Supabase: $supabaseUrl');
    if (firebaseReady && auth.isSignedIn) await registerPushToken();
  } else {
    debugPrint(
      'Supabase: NOT configured — mockup mode. '
      'Run with --dart-define-from-file=env.json',
    );
  }

  runApp(const DrFamilyOiApp());
}
