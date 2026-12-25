import 'dart:io';
import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:snapshot_pro/core/providers/camera_provider.dart';
import 'package:snapshot_pro/core/utils/sound_manager.dart';
import 'package:snapshot_pro/features/camera/widgets/bottom_control_bar.dart';
import 'package:snapshot_pro/features/camera/widgets/top_control_bar.dart';
import 'package:snapshot_pro/features/camera/widgets/filter_carousel.dart';
import 'package:snapshot_pro/l10n/app_localizations.dart';

class CameraScreen extends StatefulWidget {
  const CameraScreen({super.key});

  @override
  State<CameraScreen> createState() => _CameraScreenState();
}

class _CameraScreenState extends State<CameraScreen> 
    with TickerProviderStateMixin, WidgetsBindingObserver {
  
  late AnimationController _shutterAnimation;
  late AnimationController _flashAnimation;
  Offset? _focusPoint;
  bool _showFocusIndicator = false;
  
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    
    _shutterAnimation = AnimationController(
      vsync: this, 
      duration: const Duration(milliseconds: 300),
    );
    _flashAnimation = AnimationController(
      vsync: this, 
      duration: const Duration(milliseconds: 150),
    );
    
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _initializeCamera();
    });
  }
  
  Future<void> _initializeCamera() async {
    final provider = context.read<CameraProvider>();
    await provider.initializeCamera(CameraLensDirection.front);
  }
  
  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _shutterAnimation.dispose();
    _flashAnimation.dispose();
    super.dispose();
  }
  
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final provider = context.read<CameraProvider>();
    if (state == AppLifecycleState.inactive || 
        state == AppLifecycleState.paused) {
      provider.disposeCamera();
    } else if (state == AppLifecycleState.resumed) {
      _initializeCamera();
    }
  }
  
  void _onTapToFocus(TapDownDetails details) {
    setState(() {
      _focusPoint = details.localPosition;
      _showFocusIndicator = true;
    });
    
    final provider = context.read<CameraProvider>();
    provider.focusOnPoint(_focusPoint!);
    SoundManager.playFocusSound();
    
    Future.delayed(const Duration(seconds: 2), () {
      if (mounted) {
        setState(() => _showFocusIndicator = false);
      }
    });
  }
  
  Future<void> _takePhoto() async {
    _shutterAnimation.forward(from: 0);
    _flashAnimation.forward(from: 0);
    SoundManager.playShutterSound();
    
    final provider = context.read<CameraProvider>();
    final XFile? photo = await provider.takePicture();
    
    if (photo != null && mounted) {
      _showPreviewScreen(photo.path);
    }
  }
  
  void _showPreviewScreen(String imagePath) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => PhotoPreviewScreen(imagePath: imagePath),
      ),
    );
  }
  
  @override
  Widget build(BuildContext context) {
    final provider = context.watch<CameraProvider>();
    final l10n = AppLocalizations.of(context);
    
    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        child: Stack(
          children: [
            // Camera preview
            GestureDetector(
              onTapDown: _onTapToFocus,
              child: provider.isCameraInitialized && provider.cameraController != null
                  ? CameraPreview(provider.cameraController!)
                  : const Center(
                      child: CircularProgressIndicator(
                        color: Color(0xFFFFFC00),
                      ),
                    ),
            ),
            
            // Focus indicator
            if (_showFocusIndicator && _focusPoint != null)
              Positioned(
                left: _focusPoint!.dx - 40,
                top: _focusPoint!.dy - 40,
                child: Container(
                  width: 80,
                  height: 80,
                  decoration: BoxDecoration(
                    border: Border.all(color: Colors.yellow, width: 2),
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              ),
            
            // Flash effect
            AnimatedBuilder(
              animation: _flashAnimation,
              builder: (context, child) {
                return Opacity(
                  opacity: (1 - (_flashAnimation.value * 2 - 1).abs()).clamp(0.0, 1.0),
                  child: Container(color: Colors.white),
                );
              },
            ),
            
            // Top controls
            const Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: TopControlBar(),
            ),
            
            // Filter carousel
            const Positioned(
              bottom: 140,
              left: 0,
              right: 0,
              child: FilterCarousel(),
            ),
            
            // Bottom controls
            Positioned(
              bottom: 0,
              left: 0,
              right: 0,
              child: BottomControlBar(
                onCapture: _takePhoto,
                onToggleCamera: () => provider.toggleCamera(),
                isRecording: provider.isRecording,
              ),
            ),
            
            // No face detected message
            if (!provider.faceDetected && provider.isCameraInitialized)
              Positioned(
                top: 120,
                left: 0,
                right: 0,
                child: Center(
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 20, vertical: 12,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.black54,
                      borderRadius: BorderRadius.circular(25),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.face_retouching_natural, 
                          color: Colors.white, size: 20),
                        const SizedBox(width: 8),
                        Text(
                          '${l10n.noFaceDetected}',
                          style: const TextStyle(
                            color: Colors.white, fontSize: 13,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class PhotoPreviewScreen extends StatelessWidget {
  final String imagePath;
  
  const PhotoPreviewScreen({super.key, required this.imagePath});
  
  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        children: [
          Center(
            child: Image.file(File(imagePath), fit: BoxFit.contain),
          ),
          Positioned(
            bottom: 40,
            left: 0,
            right: 0,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                _ActionButton(
                  icon: Icons.close,
                  label: l10n.retake,
                  onTap: () => Navigator.pop(context),
                ),
                _ActionButton(
                  icon: Icons.check,
                  label: l10n.usePhoto,
                  color: Colors.green,
                  onTap: () => Navigator.pop(context),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ActionButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final Color? color;
  
  const _ActionButton({
    required this.icon,
    required this.label,
    required this.onTap,
    this.color,
  });
  
  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          CircleAvatar(
            radius: 32,
            backgroundColor: color ?? Colors.white24,
            child: Icon(icon, color: Colors.white, size: 28),
          ),
          const SizedBox(height: 8),
          Text(label, style: const TextStyle(color: Colors.white)),
        ],
      ),
    );
  }
}
