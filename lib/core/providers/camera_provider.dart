import 'package:camera/camera.dart';
import 'package:flutter/material.dart';

class CameraProvider extends ChangeNotifier {
  CameraController? _cameraController;
  bool _isCameraInitialized = false;
  bool _isRecording = false;
  bool _faceDetected = false;
  CameraLensDirection _currentDirection = CameraLensDirection.front;
  FlashMode _flashMode = FlashMode.off;
  double _beautyLevel = 0.5;
  String _currentFilter = 'original';
  
  bool get isCameraInitialized => _isCameraInitialized;
  bool get isRecording => _isRecording;
  bool get faceDetected => _faceDetected;
  CameraLensDirection get currentDirection => _currentDirection;
  FlashMode get flashMode => _flashMode;
  double get beautyLevel => _beautyLevel;
  String get currentFilter => _currentFilter;
  CameraController? get cameraController => _cameraController;
  
  Future<void> initializeCamera(CameraLensDirection direction) async {
    _isCameraInitialized = false;
    notifyListeners();

    final previousController = _cameraController;
    _cameraController = null;
    await previousController?.dispose();

    try {
      final cameras = await availableCameras();
      if (cameras.isEmpty) {
        throw CameraException('NoCamera', 'No cameras are available on this device.');
      }

      final camera = cameras.firstWhere(
        (item) => item.lensDirection == direction,
        orElse: () => cameras.first,
      );
      _currentDirection = camera.lensDirection;

      final controller = CameraController(
        camera,
        ResolutionPreset.high,
        enableAudio: true,
        imageFormatGroup: ImageFormatGroup.jpeg,
      );
      _cameraController = controller;
      await controller.initialize();

      // Optional controls vary by device; they must not prevent preview startup.
      try {
        await controller.setFocusMode(FocusMode.auto);
        await controller.setExposureMode(ExposureMode.auto);
      } on CameraException {
        // Keep the initialized preview even if a camera control is unsupported.
      }

      _isCameraInitialized = controller.value.isInitialized;
    } catch (_) {
      await _cameraController?.dispose();
      _cameraController = null;
      _isCameraInitialized = false;
    }
    notifyListeners();
  }
  
  Future<XFile?> takePicture() async {
    if (_cameraController == null || !_cameraController!.value.isInitialized) {
      return null;
    }
    return await _cameraController!.takePicture();
  }
  
  Future<void> toggleCamera() async {
    final newDirection = _currentDirection == CameraLensDirection.front
        ? CameraLensDirection.back
        : CameraLensDirection.front;
    await initializeCamera(newDirection);
  }
  
  Future<void> focusOnPoint(Offset point) async {
    if (_cameraController == null) return;
    try {
      await _cameraController!.setFocusPoint(point);
      await _cameraController!.setFocusMode(FocusMode.auto);
    } catch (e) {
      // Ignore focus errors
    }
  }
  
  Future<void> toggleFlash() async {
    final nextMode = switch (_flashMode) {
      FlashMode.off => FlashMode.auto,
      FlashMode.auto => FlashMode.always,
      FlashMode.always => FlashMode.torch,
      FlashMode.torch => FlashMode.off,
    };

    try {
      await _cameraController?.setFlashMode(nextMode);
      _flashMode = nextMode;
      notifyListeners();
    } on CameraException {
      // Unsupported flash modes are ignored without crashing the camera screen.
    }
  }
  
  void setBeautyLevel(double level) {
    _beautyLevel = level;
    notifyListeners();
  }
  
  void setFilter(String filter) {
    _currentFilter = filter;
    notifyListeners();
  }
  
  void disposeCamera() {
    final controller = _cameraController;
    _cameraController = null;
    _isCameraInitialized = false;
    controller?.dispose();
  }
  
  @override
  void dispose() {
    disposeCamera();
    super.dispose();
  }
}
