import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:shared_preferences/shared_preferences.dart';

class ThemeCubit extends Cubit<ThemeMode> {
  final SharedPreferences sharedPreferences;
  static const String _themeKey = 'isDarkMode';

  ThemeCubit(this.sharedPreferences) : super(ThemeMode.light) {
    _loadTheme();
  }

  void _loadTheme() {
    final isDarkMode = sharedPreferences.getBool(_themeKey) ?? false;
    emit(isDarkMode ? ThemeMode.dark : ThemeMode.light);
  }

  void toggleTheme() {
    if (state == ThemeMode.light) {
      sharedPreferences.setBool(_themeKey, true);
      emit(ThemeMode.dark);
    } else {
      sharedPreferences.setBool(_themeKey, false);
      emit(ThemeMode.light);
    }
  }

  bool get isDarkMode => state == ThemeMode.dark;
}
