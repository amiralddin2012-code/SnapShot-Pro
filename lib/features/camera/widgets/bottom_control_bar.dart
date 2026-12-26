import 'package:flutter/material.dart';
import 'package:snapshot_pro/core/utils/sound_manager.dart';
import 'package:snapshot_pro/l10n/app_localizations.dart';

class BottomControlBar extends StatelessWidget {
  final VoidCallback onCaptureDown;
  final VoidCallback onCaptureUp;
  final VoidCallback onCaptureCancel;
  final VoidCallback onToggleCamera;
  final VoidCallback? onOpenGallery;
  final VoidCallback? onOpenFilters;
  final VoidCallback? onOpenBeauty;
  final VoidCallback? onOpenStickers;
  final VoidCallback? onOpenTemplates;
  final VoidCallback? onOpenEffects;
  final bool isRecording;
  final int recordingSeconds;
  final bool recordingBlink;
  final bool videoMode;
  final bool audioEnabled;
  final ValueChanged<bool>? onVideoModeChanged;
  final VoidCallback? onToggleAudio;

  const BottomControlBar({
    super.key,
    required this.onCaptureDown,
    required this.onCaptureUp,
    required this.onCaptureCancel,
    required this.onToggleCamera,
    this.onOpenGallery,
    this.onOpenFilters,
    this.onOpenBeauty,
    this.onOpenStickers,
    this.onOpenTemplates,
    this.onOpenEffects,
    this.isRecording = false,
    this.recordingSeconds = 0,
    this.recordingBlink = true,
    this.videoMode = false,
    this.audioEnabled = false,
    this.onVideoModeChanged,
    this.onToggleAudio,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(26, 10, 26, 14),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            _CircleIconButton(
              icon: Icons.photo_library_outlined,
              tooltip: l10n.gallery,
              onTap: () {
                SoundManager.playClickSound();
                onOpenGallery?.call();
              },
            ),
            _CaptureButton(onCaptureDown: onCaptureDown, onCaptureUp: onCaptureUp, onCaptureCancel: onCaptureCancel, isRecording: isRecording,
              recordingSeconds: recordingSeconds, recordingBlink: recordingBlink),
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
      child: Material(
        color: Colors.black.withOpacity(.34),
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: SizedBox(
            width: 52,
            height: 52,
            child: Icon(icon, color: Colors.white, size: 25),
          ),
        ),
      ),
    );
  }
}

class _CaptureButton extends StatelessWidget {
  final VoidCallback onCaptureDown;
  final VoidCallback onCaptureUp;
  final VoidCallback onCaptureCancel;
  final bool isRecording;
  final int recordingSeconds;
  final bool recordingBlink;

  const _CaptureButton({
    required this.onCaptureDown,
    required this.onCaptureUp,
    required this.onCaptureCancel,
    required this.isRecording,
    required this.recordingSeconds,
    required this.recordingBlink,
  });

  @override
  Widget build(BuildContext context) {
    return Listener(
      behavior: HitTestBehavior.opaque,
      onPointerDown: (_) => onCaptureDown(),
      onPointerUp: (_) => onCaptureUp(),
      onPointerCancel: (_) => onCaptureCancel(),
      child: SizedBox(
        width: 86,
        height: 86,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            ClipOval(
              child: Stack(
                fit: StackFit.expand,
                children: [
              const ColoredBox(color: Color(0xFFFFFC00)),
              Image.asset(
                'assets/images/shutter_cat.webp',
                fit: BoxFit.contain,
                errorBuilder: (_, __, ___) => const Icon(
                  Icons.camera_alt,
                  color: Colors.black,
                  size: 38,
                ),
              ),
                  if (isRecording)
                    Align(
                      alignment: Alignment.bottomRight,
                      child: Padding(
                        padding: const EdgeInsets.all(7),
                        child: AnimatedOpacity(
                          opacity: recordingBlink ? 1 : .12,
                          duration: const Duration(milliseconds: 180),
                          child: Container(
                            width: 13,
                            height: 13,
                            decoration: const BoxDecoration(
                              color: Colors.red,
                              shape: BoxShape.circle,
                              border: Border.fromBorderSide(
                                BorderSide(color: Colors.white, width: 1),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            if (isRecording)
              Positioned(
                top: -25,
                left: -12,
                right: -12,
                child: Text(
                  '${(recordingSeconds ~/ 60).toString().padLeft(2, '0')}:${(recordingSeconds % 60).toString().padLeft(2, '0')}',
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                    shadows: [Shadow(color: Colors.black, blurRadius: 4)],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
