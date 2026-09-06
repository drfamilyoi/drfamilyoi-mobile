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
    await Supabase.initialize(url: supabaseUrl, anonKey: supabaseAnonKey);
    auth.supabaseReady = true;
  }

  runApp(const DrFamilyOiApp());
}
