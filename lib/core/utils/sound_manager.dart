import 'package:audioplayers/audioplayers.dart';

class SoundManager {
  static final AudioPlayer _player = AudioPlayer();
  static bool _enabled = true;
  
  static const Map<String, String> _sounds = {
    'shutter': 'assets/sounds/shutter.mp3',
    'focus': 'assets/sounds/focus.mp3',
    'click': 'assets/sounds/click.mp3',
    'filter_change': 'assets/sounds/filter_change.mp3',
    'sticker_apply': 'assets/sounds/sticker_apply.mp3',
  };
  
  static Future<void> playShutterSound() async {
    if (!_enabled) return;
    await _play('shutter');
  }
  
  static Future<void> playFocusSound() async {
    if (!_enabled) return;
    await _play('focus');
  }
  
  static Future<void> playClickSound() async {
    if (!_enabled) return;
    await _play('click');
  }
  
  static Future<void> playFilterChangeSound() async {
    if (!_enabled) return;
    await _play('filter_change');
  }
  
  static Future<void> playStickerApplySound() async {
    if (!_enabled) return;
    await _play('sticker_apply');
  }
  
  static Future<void> _play(String key) async {
    try {
      final path = _sounds[key];
      if (path != null) {
        await _player.play(AssetSource(path));
      }
    } catch (e) {
      // Ignore audio errors
    }
  }
  
  static void setEnabled(bool enabled) {
    _enabled = enabled;
  }
  
  static void dispose() {
    _player.dispose();
  }
}
