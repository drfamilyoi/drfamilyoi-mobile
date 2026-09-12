import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'features/auth/auth_service.dart' as auth;
import 'features/auth/push_notification_service.dart';
import 'prototype/app.dart';

Future<void> main() async {
  const supabaseUrl = String.fromEnvironment('SUPABASE_URL');
  const supabaseAnonKey = String.fromEnvironment('SUPABASE_ANON_KEY');

  WidgetsFlutterBinding.ensureInitialized();

  // No firebase_options.dart: this is Android-only, and Firebase.initializeApp()
  // reads the config the google-services Gradle plugin generates from
  // android/app/google-services.json at build time. Guarded like the Supabase
  // block below — the 55-screen prototype tap-through must keep working on a
  // checkout that has not dropped that file in yet.
  var firebaseReady = false;
  try {
    await Firebase.initializeApp();
    await initNotificationChannel();
    firebaseReady = true;
  } catch (e) {
    debugPrint('Firebase: NOT configured — no google-services.json? ($e)');
  }

  // Only initialize Supabase when credentials are supplied via --dart-define,
  // so the prototype still runs standalone.
  if (supabaseUrl.isNotEmpty && supabaseAnonKey.isNotEmpty) {
    await Supabase.initialize(url: supabaseUrl, publishableKey: supabaseAnonKey);
    auth.supabaseReady = true;
    debugPrint('Supabase: $supabaseUrl');
    // Covers a relaunch with an already-open session, where no signIn() call
    // happens this run — otherwise a token that rotated while the app was
    // closed never gets written back.
    if (firebaseReady && auth.isSignedIn) await registerPushToken();
  } else {
    // Said out loud because the fallback is silent otherwise: pressing Run in
    // Android Studio without --dart-define-from-file=env.json gives you the
    // mockup tap-through and no error anywhere.
    debugPrint('Supabase: NOT configured — mockup mode. '
        'Run with --dart-define-from-file=env.json');
  }

  runApp(const DrFamilyOiApp());
}
