import 'dart:async';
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
    try {
      final cameras = await availableCameras();
      final camera = cameras.firstWhere(
        (c) => c.lensDirection == direction,
        orElse: () => cameras.first,
      );
      
      _currentDirection = direction;
      _cameraController = CameraController(
        camera,
        ResolutionPreset.high,
        enableAudio: true,
        imageFormatGroup: ImageFormatGroup.jpeg,
      );
      
      await _cameraController!.initialize();
      await _cameraController!.setFocusMode(FocusMode.auto);
      await _cameraController!.setExposureMode(ExposureMode.auto);
      
      _isCameraInitialized = true;
      notifyListeners();
    } catch (e) {
      _isCameraInitialized = false;
      notifyListeners();
    }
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
    
    await _cameraController?.dispose();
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
  
  void toggleFlash() {
    switch (_flashMode) {
      case FlashMode.off:
        _flashMode = FlashMode.auto;
        break;
      case FlashMode.auto:
        _flashMode = FlashMode.always;
        break;
      case FlashMode.always:
        _flashMode = FlashMode.torch;
        break;
      case FlashMode.torch:
        _flashMode = FlashMode.off;
        break;
    }
    _cameraController?.setFlashMode(_flashMode);
    notifyListeners();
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
    _cameraController?.dispose();
    _cameraController = null;
    _isCameraInitialized = false;
  }
  
  @override
  void dispose() {
    disposeCamera();
    super.dispose();
  }
}
