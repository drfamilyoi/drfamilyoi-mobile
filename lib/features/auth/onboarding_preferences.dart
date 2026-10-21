import 'package:shared_preferences/shared_preferences.dart';

/// Device-level introduction state; signing out must not reset it.
class OnboardingPreferences {
  static const completedKey = 'introduction_completed';

  static Future<bool> completed() async =>
      (await SharedPreferences.getInstance()).getBool(completedKey) ?? false;

  static Future<void> complete() async {
    await (await SharedPreferences.getInstance()).setBool(completedKey, true);
  }
}
