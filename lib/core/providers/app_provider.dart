import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

class AppProvider extends ChangeNotifier {
  Locale _currentLocale = const Locale('ar');
  bool _soundEnabled = true;
  bool _vibrationEnabled = true;

  Locale get currentLocale => _currentLocale;
  bool get soundEnabled => _soundEnabled;
  bool get vibrationEnabled => _vibrationEnabled;

  AppProvider() {
    _loadSettings();
  }

  Future<void> _loadSettings() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final languageCode = prefs.getString('language_v2') ?? 'ar';
      const supportedLanguages = {'ar', 'en', 'fr', 'de', 'es', 'pt'};
      _currentLocale = Locale(
        supportedLanguages.contains(languageCode) ? languageCode : 'ar',
      );
      _soundEnabled = prefs.getBool('sound_enabled') ?? true;
      _vibrationEnabled = prefs.getBool('vibration_enabled') ?? true;
      notifyListeners();
    } catch (_) {
      // Keep safe defaults if preferences are unavailable.
    }
  }

  Future<void> setLanguage(String languageCode) async {
    const supportedLanguages = {'ar', 'en', 'fr', 'de', 'es', 'pt'};
    if (!supportedLanguages.contains(languageCode)) return;

    _currentLocale = Locale(languageCode);
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('language_v2', languageCode);
    } catch (_) {
      // The selected language remains active for the current session.
    }
  }

  Future<void> setSoundEnabled(bool enabled) async {
    _soundEnabled = enabled;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool('sound_enabled', enabled);
    } catch (_) {
      // Keep the in-memory preference.
    }
  }

  Future<void> setVibrationEnabled(bool enabled) async {
    _vibrationEnabled = enabled;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool('vibration_enabled', enabled);
    } catch (_) {
      // Keep the in-memory preference.
    }
  }
}
