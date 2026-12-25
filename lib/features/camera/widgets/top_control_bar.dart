import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:snapshot_pro/core/providers/camera_provider.dart';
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
                onTap: () {},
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
                onTap: () {},
              ),
              const SizedBox(width: 12),
              _TopIcon(
                icon: Icons.grid_on,
                tooltip: l10n.grid,
                onTap: () {},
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
