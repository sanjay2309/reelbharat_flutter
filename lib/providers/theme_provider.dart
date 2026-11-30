import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

const String _keyThemeMode = 'theme_mode'; // 'light' | 'dark' | 'system'

class ThemeProvider extends ChangeNotifier {
  ThemeMode _themeMode = ThemeMode.system;
  bool _loaded = false;

  ThemeMode get themeMode => _themeMode;
  bool get isDark => _themeMode == ThemeMode.dark;
  bool get isLight => _themeMode == ThemeMode.light;
  bool get isSystem => _themeMode == ThemeMode.system;
  bool get loaded => _loaded;

  Future<void> load() async {
    if (_loaded) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final s = prefs.getString(_keyThemeMode);
      if (s == 'dark') {
        _themeMode = ThemeMode.dark;
      } else if (s == 'light')
        _themeMode = ThemeMode.light;
      else
        _themeMode = ThemeMode.system;
    } catch (_) {}
    _loaded = true;
    notifyListeners();
  }

  Future<void> setThemeMode(ThemeMode mode) async {
    if (_themeMode == mode) return;
    _themeMode = mode;
    try {
      final prefs = await SharedPreferences.getInstance();
      if (mode == ThemeMode.dark) {
        await prefs.setString(_keyThemeMode, 'dark');
      } else if (mode == ThemeMode.light)
        await prefs.setString(_keyThemeMode, 'light');
      else
        await prefs.setString(_keyThemeMode, 'system');
    } catch (_) {}
    notifyListeners();
  }
}
