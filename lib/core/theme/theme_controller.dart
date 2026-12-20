import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app_theme.dart';

/// Every theme the user can pick.
enum AppThemeChoice { system, light, dark, blush, midnight }

class ThemeController extends GetxController {
  final choice = AppThemeChoice.system.obs;
  final themeMode = ThemeMode.system.obs;
  final isDarkMode = false.obs;

  /// Theme data used when the app is in light mode (Light or Blush).
  ThemeData get lightTheme =>
      choice.value == AppThemeChoice.blush ? AppTheme.blush : AppTheme.light;

  /// Theme data used when the app is in dark mode (Dark or Midnight).
  ThemeData get darkTheme =>
      choice.value == AppThemeChoice.midnight ? AppTheme.midnight : AppTheme.dark;

  @override
  void onInit() {
    super.onInit();
    _load();
  }

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getString('appTheme');
    // Old 'themeMode' key is ignored on purpose, so everyone starts on System default.
    _apply(AppThemeChoice.values.firstWhere(
          (c) => c.name == saved,
      orElse: () => AppThemeChoice.system,
    ));
  }

  /// Changes the theme now and remembers it.
  void setTheme(AppThemeChoice c) {
    _apply(c);
    SharedPreferences.getInstance().then((prefs) => prefs.setString('appTheme', c.name));
  }

  /// Kept for older callers: a simple on/off switch between Light and Dark.
  void toggleTheme(bool dark) {
    setTheme(dark ? AppThemeChoice.dark : AppThemeChoice.light);
  }

  void _apply(AppThemeChoice c) {
    choice.value = c;
    themeMode.value = switch (c) {
      AppThemeChoice.system => ThemeMode.system,
      AppThemeChoice.light || AppThemeChoice.blush => ThemeMode.light,
      AppThemeChoice.dark || AppThemeChoice.midnight => ThemeMode.dark,
    };
    isDarkMode.value = c == AppThemeChoice.dark || c == AppThemeChoice.midnight;
  }
}