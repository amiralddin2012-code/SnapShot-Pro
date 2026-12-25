import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:snapshot_pro/core/providers/camera_provider.dart';
import 'package:snapshot_pro/core/providers/app_provider.dart';
import 'package:snapshot_pro/core/utils/sound_manager.dart';
import 'package:snapshot_pro/l10n/app_localizations.dart';

class TopControlBar extends StatelessWidget {
  const TopControlBar({super.key});

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<CameraProvider>();
    final l10n = AppLocalizations.of(context);

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Row(
            children: [
              _TopIcon(
                icon: Icons.settings_outlined,
                tooltip: l10n.settings,
                onTap: () => _showSettings(context),
              ),
              const SizedBox(width: 12),
              _TopIcon(
                icon: _flashIcon(provider.flashMode),
                tooltip: l10n.flash,
                onTap: () {
                  SoundManager.playClickSound();
                  provider.toggleFlash();
                },
              ),
            ],
          ),
          Row(
            children: [
              _TopIcon(
                icon: Icons.timer_outlined,
                tooltip: l10n.timer,
                onTap: () => _showTimer(context, provider),
              ),
              const SizedBox(width: 12),
              _TopIcon(
                icon: provider.gridEnabled ? Icons.grid_on : Icons.grid_off,
                tooltip: l10n.grid,
                onTap: provider.toggleGrid,
              ),
            ],
          ),
        ],
      ),
    );
  }

  IconData _flashIcon(FlashMode mode) {
    switch (mode) {
      case FlashMode.off: return Icons.flash_off;
      case FlashMode.auto: return Icons.flash_auto;
      case FlashMode.always: return Icons.flash_on;
      case FlashMode.torch: return Icons.flashlight_on;
    }
  }
}

class _TopIcon extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  const _TopIcon({
    required this.icon,
    required this.tooltip,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: Icon(icon, color: Colors.white, size: 26),
        ),
      ),
    );
  }
}

void _showSettings(BuildContext context) {
  final app = context.read<AppProvider>();
  showModalBottomSheet<void>(
    context: context,
    backgroundColor: const Color(0xFF202020),
    builder: (sheetContext) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: Text(
              AppLocalizations.of(context).locale.languageCode == 'ar' ? 'لغة التطبيق' : 'App language',
              style: const TextStyle(color: Colors.white, fontSize: 18),
            ),
          ),
          for (final item in const [
            ('ar', 'العربية'), ('en', 'English'), ('fr', 'Français'),
            ('de', 'Deutsch'), ('es', 'Español'), ('pt', 'Português'),
          ])
            ListTile(
              title: Text(item.$2, style: const TextStyle(color: Colors.white)),
              trailing: app.currentLocale.languageCode == item.$1
                  ? const Icon(Icons.check, color: Colors.amber)
                  : null,
              onTap: () {
                app.setLanguage(item.$1);
                Navigator.pop(sheetContext);
              },
            ),
        ],
      ),
    ),
  );
}

void _showTimer(BuildContext context, CameraProvider provider) {
  showModalBottomSheet<void>(
    context: context,
    backgroundColor: const Color(0xFF202020),
    builder: (sheetContext) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: Text(
              AppLocalizations.of(context).locale.languageCode == 'ar' ? 'مؤقت التصوير' : 'Photo timer',
              style: const TextStyle(color: Colors.white, fontSize: 18),
            ),
          ),
          for (final seconds in [0, 3, 5, 10])
            ListTile(
              title: Text(
                AppLocalizations.of(context).locale.languageCode == 'ar'
                    ? (seconds == 0 ? 'إيقاف' : '$seconds ثوانٍ')
                    : (seconds == 0 ? 'Off' : '$seconds seconds'),
                style: const TextStyle(color: Colors.white),
              ),
              trailing: provider.timerSeconds == seconds
                  ? const Icon(Icons.check, color: Colors.amber)
                  : null,
              onTap: () {
                provider.setTimerSeconds(seconds);
                Navigator.pop(sheetContext);
              },
            ),
        ],
      ),
    ),
  );
}
