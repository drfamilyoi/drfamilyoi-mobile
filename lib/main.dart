import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'features/auth/auth_service.dart' as auth;
import 'prototype/app.dart';

Future<void> main() async {
  const supabaseUrl = String.fromEnvironment('SUPABASE_URL');
  const supabaseAnonKey = String.fromEnvironment('SUPABASE_ANON_KEY');

  WidgetsFlutterBinding.ensureInitialized();
  // Only initialize Supabase when credentials are supplied via --dart-define,
  // so the prototype still runs standalone.
  if (supabaseUrl.isNotEmpty && supabaseAnonKey.isNotEmpty) {
    await Supabase.initialize(url: supabaseUrl, publishableKey: supabaseAnonKey);
    auth.supabaseReady = true;
    debugPrint('Supabase: $supabaseUrl');
  } else {
    // Said out loud because the fallback is silent otherwise: pressing Run in
    // Android Studio without --dart-define-from-file=env.json gives you the
    // mockup tap-through and no error anywhere.
    debugPrint('Supabase: NOT configured — mockup mode. '
        'Run with --dart-define-from-file=env.json');
  }

  runApp(const DrFamilyOiApp());
}
