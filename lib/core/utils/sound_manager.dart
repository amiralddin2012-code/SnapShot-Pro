import 'package:flutter/services.dart';

class SoundManager {
  static bool _enabled = true;

  static Future<void> playShutterSound() => _play(SystemSoundType.alert);
  static Future<void> playFocusSound() => _play(SystemSoundType.click);
  static Future<void> playClickSound() => _play(SystemSoundType.click);
  static Future<void> playFilterChangeSound() => _play(SystemSoundType.click);
  static Future<void> playStickerApplySound() => _play(SystemSoundType.click);

  static Future<void> _play(SystemSoundType type) async {
    if (!_enabled) return;
    try {
      await SystemSound.play(type);
    } catch (_) {
      // System sounds may be unavailable on some devices.
    }
  }

  static void setEnabled(bool enabled) {
    _enabled = enabled;
  }

  static void dispose() {}
}
