import 'package:flutter/material.dart';
import 'package:snapshot_pro/core/utils/sound_manager.dart';
import 'package:snapshot_pro/l10n/app_localizations.dart';

class BottomControlBar extends StatelessWidget {
  final VoidCallback onCapture;
  final VoidCallback onToggleCamera;
  final VoidCallback? onOpenGallery;
  final VoidCallback? onOpenFilters;
  final VoidCallback? onOpenBeauty;
  final VoidCallback? onOpenStickers;
  final VoidCallback? onOpenTemplates;
  final VoidCallback? onOpenEffects;
  final bool isRecording;
  final bool videoMode;
  final bool audioEnabled;
  final ValueChanged<bool>? onVideoModeChanged;
  final VoidCallback? onToggleAudio;

  const BottomControlBar({
    super.key,
    required this.onCapture,
    required this.onToggleCamera,
    this.onOpenGallery,
    this.onOpenFilters,
    this.onOpenBeauty,
    this.onOpenStickers,
    this.onOpenTemplates,
    this.onOpenEffects,
    this.isRecording = false,
    this.videoMode = false,
    this.audioEnabled = false,
    this.onVideoModeChanged,
    this.onToggleAudio,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);

    return Container(
      padding: const EdgeInsets.only(bottom: 20, top: 12),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.bottomCenter,
          end: Alignment.topCenter,
          colors: [
            Colors.black.withOpacity(0.85),
            Colors.transparent,
          ],
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                _ToolButton(
                  icon: Icons.face_retouching_natural,
                  label: l10n.reshape,
                  onTap: () {
                    SoundManager.playClickSound();
                    onOpenBeauty?.call();
                  },
                ),
                _ToolButton(
                  icon: Icons.tune,
                  label: l10n.filters,
                  onTap: () {
                    SoundManager.playClickSound();
                    onOpenFilters?.call();
                  },
                ),
                const SizedBox(width: 70),
                _ToolButton(
                  icon: Icons.auto_awesome,
                  label: AppLocalizations.of(context).locale.languageCode == 'ar'
                      ? 'القوالب' : 'Templates',
                  onTap: () {
                    SoundManager.playClickSound();
                    onOpenTemplates?.call();
                  },
                ),
                _ToolButton(
                  icon: Icons.blur_on,
                  label: AppLocalizations.of(context).locale.languageCode == 'ar'
                      ? 'المؤثرات' : 'Effects',
                  onTap: () {
                    SoundManager.playClickSound();
                    onOpenEffects?.call();
                  },
                ),
                _ToolButton(
                  icon: Icons.emoji_emotions_outlined,
                  label: l10n.stickers,
                  onTap: () {
                    SoundManager.playClickSound();
                    onOpenStickers?.call();
                  },
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              _ModePill(
                label: AppLocalizations.of(context).locale.languageCode == 'ar'
                    ? 'صورة' : 'Photo',
                selected: !videoMode,
                onTap: isRecording ? null : () => onVideoModeChanged?.call(false),
              ),
              const SizedBox(width: 10),
              _ModePill(
                label: AppLocalizations.of(context).locale.languageCode == 'ar'
                    ? 'فيديو' : 'Video',
                selected: videoMode,
                onTap: isRecording ? null : () => onVideoModeChanged?.call(true),
              ),
              if (videoMode) ...[
                const SizedBox(width: 18),
                _CircleIconButton(
                  icon: audioEnabled ? Icons.mic : Icons.mic_off,
                  tooltip: audioEnabled
                      ? (AppLocalizations.of(context).locale.languageCode == 'ar'
                          ? 'الصوت مفعّل' : 'Audio on')
                      : (AppLocalizations.of(context).locale.languageCode == 'ar'
                          ? 'التسجيل بلا صوت' : 'Record silently'),
                  onTap: isRecording ? () {} : () => onToggleAudio?.call(),
                ),
              ],
            ],
          ),
          const SizedBox(height: 12),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              _CircleIconButton(
                icon: Icons.photo_library_outlined,
                tooltip: l10n.gallery,
                onTap: () {
                  SoundManager.playClickSound();
                  onOpenGallery?.call();
                },
              ),
              _CaptureButton(
                onCapture: onCapture,
                isRecording: isRecording,
              ),
              _CircleIconButton(
                icon: Icons.flip_camera_ios_outlined,
                tooltip: l10n.switchCamera,
                onTap: () {
                  SoundManager.playClickSound();
                  onToggleCamera();
                },
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ModePill extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback? onTap;

  const _ModePill({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
        decoration: BoxDecoration(
          color: selected ? const Color(0xFFFFD54F) : Colors.white12,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: selected ? const Color(0xFFFFD54F) : Colors.white30),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: selected ? Colors.black : Colors.white,
            fontWeight: FontWeight.w700,
            fontSize: 12,
          ),
        ),
      ),
    );
  }
}

class _ToolButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  const _ToolButton({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, color: Colors.white, size: 26),
          const SizedBox(height: 4),
          Text(
            label,
            style: const TextStyle(
              color: Colors.white70,
              fontSize: 11,
              fontWeight: FontWeight.w500,
              fontFamily: 'Cairo',
            ),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }
}

class _CircleIconButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  const _CircleIconButton({
    required this.icon,
    required this.tooltip,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          width: 48,
          height: 48,
          decoration: BoxDecoration(
            color: Colors.white.withOpacity(0.15),
            shape: BoxShape.circle,
            border: Border.all(color: Colors.white30, width: 1),
          ),
          child: Icon(icon, color: Colors.white, size: 24),
        ),
      ),
    );
  }
}

class _CaptureButton extends StatelessWidget {
  final VoidCallback onCapture;
  final bool isRecording;

  const _CaptureButton({
    required this.onCapture,
    required this.isRecording,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onCapture,
      child: Container(
        width: 78,
        height: 78,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(
            color: isRecording ? Colors.red : Colors.white,
            width: 4,
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.all(5),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            decoration: BoxDecoration(
              shape: isRecording ? BoxShape.rectangle : BoxShape.circle,
              borderRadius: isRecording ? BorderRadius.circular(14) : null,
              color: isRecording ? Colors.red : Colors.white,
            ),
          ),
        ),
      ),
    );
  }
}
