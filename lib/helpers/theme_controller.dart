import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Pengelola tema global (Otomatis ikut sistem HP, Mode Terang, atau Mode Gelap)
/// yang tersimpan di SharedPreferences agar bertahan saat aplikasi dibuka ulang.
class ThemeController {
  static final ThemeController _instance = ThemeController._internal();
  factory ThemeController() => _instance;
  ThemeController._internal();

  static const String _prefKey = 'app_theme_mode';

  final ValueNotifier<ThemeMode> modeNotifier = ValueNotifier<ThemeMode>(
    ThemeMode.system,
  );

  ThemeMode get mode => modeNotifier.value;

  Future<void> init() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final String? stored = prefs.getString(_prefKey);
      modeNotifier.value = decodeMode(stored);
    } catch (_) {
      modeNotifier.value = ThemeMode.system;
    }
  }

  Future<void> setThemeMode(ThemeMode nextMode) async {
    if (modeNotifier.value != nextMode) {
      modeNotifier.value = nextMode;
    }
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_prefKey, encodeMode(nextMode));
    } catch (_) {}
  }

  bool isDarkFor(Brightness platformBrightness) {
    return resolveIsDark(mode: mode, platformBrightness: platformBrightness);
  }

  static bool resolveIsDark({
    required ThemeMode mode,
    required Brightness platformBrightness,
  }) {
    switch (mode) {
      case ThemeMode.dark:
        return true;
      case ThemeMode.light:
        return false;
      case ThemeMode.system:
        return platformBrightness == Brightness.dark;
    }
  }

  static String encodeMode(ThemeMode mode) {
    switch (mode) {
      case ThemeMode.light:
        return 'light';
      case ThemeMode.dark:
        return 'dark';
      case ThemeMode.system:
        return 'system';
    }
  }

  static ThemeMode decodeMode(String? raw) {
    switch (raw?.trim().toLowerCase()) {
      case 'light':
        return ThemeMode.light;
      case 'dark':
        return ThemeMode.dark;
      case 'system':
      default:
        return ThemeMode.system;
    }
  }

  static String labelFor(ThemeMode mode) {
    switch (mode) {
      case ThemeMode.system:
        return 'Ikuti Sistem HP';
      case ThemeMode.light:
        return 'Mode Terang';
      case ThemeMode.dark:
        return 'Mode Gelap';
    }
  }

  static IconData iconFor(ThemeMode mode) {
    switch (mode) {
      case ThemeMode.system:
        return LucideIcons.monitorSmartphone;
      case ThemeMode.light:
        return LucideIcons.sun;
      case ThemeMode.dark:
        return LucideIcons.moon;
    }
  }
}
