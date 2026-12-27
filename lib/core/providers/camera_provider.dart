import 'dart:io';
import 'package:camera/camera.dart';
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:flutter/material.dart';

class CameraProvider extends ChangeNotifier {
  CameraController? _cameraController;
  bool _isCameraInitialized = false;
  bool _isInitializing = false;
  bool _isRecording = false;
  bool _audioEnabled = false;
  bool _faceDetected = false;
  String? _cameraError;
  CameraLensDirection _currentDirection = CameraLensDirection.front;
  FlashMode _flashMode = FlashMode.off;
  double _beautyLevel = 0.0;
  String _currentFilter = 'original';
  bool _gridEnabled = false;
  int _timerSeconds = 0;
  String _videoQuality = 'HD';
  bool _disposed = false;

  bool get isCameraInitialized => _isCameraInitialized;
  bool get isInitializing => _isInitializing;
  bool get isRecording => _isRecording;
  bool get audioEnabled => _audioEnabled;
  bool get faceDetected => _faceDetected;
  String? get cameraError => _cameraError;
  CameraLensDirection get currentDirection => _currentDirection;
  FlashMode get flashMode => _flashMode;
  double get beautyLevel => _beautyLevel;
  String get currentFilter => _currentFilter;
  bool get gridEnabled => _gridEnabled;
  int get timerSeconds => _timerSeconds;
  String get videoQuality => _videoQuality;
  CameraController? get cameraController => _cameraController;

  Future<void> initializeCamera(CameraLensDirection direction, {bool force = false}) async {
    if (Platform.isAndroid) {
      await _initializeNativeCamera(direction, force: force);
      return;
    }
    if (_isInitializing || _disposed) return;
    if (!force && _isCameraInitialized && _cameraController != null &&
        _currentDirection == direction && _cameraController!.value.isInitialized) return;

    _isInitializing = true;
    _isCameraInitialized = false;
    _cameraError = null;
    notifyListeners();

    final previousController = _cameraController;
    _cameraController = null;
    try {
      await previousController?.dispose();
    } catch (_) {}

    CameraController? controller;
    try {
      final cameras = await availableCameras();
      if (cameras.isEmpty) {
        throw CameraException('NoCamera', 'لم يتم العثور على كاميرا متاحة على هذا الجهاز.');
      }
      final matching = cameras.where((camera) => camera.lensDirection == direction);
      final camera = matching.isNotEmpty ? matching.first : cameras.first;
      _currentDirection = camera.lensDirection;

      // Photo mode does not need microphone access.
      controller = CameraController(camera, ResolutionPreset.high, enableAudio: _audioEnabled);
      _cameraController = controller;
      await controller.initialize();
      if (!controller.value.isInitialized) {
        throw CameraException('CameraNotInitialized', 'لم تكتمل تهيئة الكاميرا.');
      }
      try { await controller.setFocusMode(FocusMode.auto); } on CameraException {}
      try { await controller.setExposureMode(ExposureMode.auto); } on CameraException {}
      _isCameraInitialized = true;
      _flashMode = FlashMode.off;
    } catch (error) {
      if (identical(_cameraController, controller)) _cameraController = null;
      try { await controller?.dispose(); } catch (_) {}
      _isCameraInitialized = false;
      _cameraError = _friendlyCameraError(error);
    } finally {
      _isInitializing = false;
      if (!_disposed) notifyListeners();
    }
  }

  Future<void> _initializeNativeCamera(CameraLensDirection direction, {bool force = false}) async {
    if (_isInitializing || _disposed) return;
    if (!force && _isCameraInitialized && _currentDirection == direction) return;
    _isInitializing = true;
    _isCameraInitialized = false;
    _cameraError = null;
    notifyListeners();
    try {
      final permission = await Permission.camera.request();
      if (!permission.isGranted) {
        throw PlatformException(
          code: 'CameraAccessDenied',
          message: 'تم رفض إذن الكاميرا. اسمح للتطبيق باستخدام الكاميرا من إعدادات الهاتف.',
        );
      }
      await const MethodChannel('snapshot_pro/camera').invokeMethod<bool>(
        'initialize',
        {'direction': direction == CameraLensDirection.front ? 'front' : 'back'},
      );
      _currentDirection = direction;
      _isCameraInitialized = true;
    } catch (error) {
      _cameraError = _friendlyCameraError(error);
      _isCameraInitialized = false;
    } finally {
      _isInitializing = false;
      if (!_disposed) notifyListeners();
    }
  }

  String _friendlyCameraError(Object error) {
    if (error is CameraException) {
      switch (error.code) {
        case 'CameraAccessDenied':
        case 'CameraAccessDeniedWithoutPrompt':
          return 'تم رفض إذن الكاميرا. اسمح للتطبيق باستخدام الكاميرا من إعدادات الهاتف.';
        case 'CameraAccessDeniedPermanently':
          return 'إذن الكاميرا مرفوض نهائياً. افتح إعدادات التطبيق وفعّل إذن الكاميرا.';
        case 'NoCamera':
          return error.description ?? 'لا توجد كاميرا متاحة.';
        default:
          return error.description?.isNotEmpty == true
              ? error.description!
              : 'تعذر تشغيل الكاميرا (' + error.code + ').';
      }
    }
    return 'تعذر تشغيل الكاميرا: ' + error.toString();
  }

  Future<XFile?> takePicture() async {
    if (Platform.isAndroid) {
      try {
        final path = await const MethodChannel('snapshot_pro/camera')
            .invokeMethod<String>('takePicture');
        return path == null ? null : XFile(path);
      } on PlatformException catch (error) {
        _cameraError = error.message ?? 'تعذر التقاط الصورة.';
        notifyListeners();
        return null;
      }
    }
    final controller = _cameraController;
    if (!_isCameraInitialized || controller == null ||
        !controller.value.isInitialized || controller.value.isTakingPicture) return null;
    try {
      return await controller.takePicture();
    } on CameraException catch (error) {
      _cameraError = _friendlyCameraError(error);
      notifyListeners();
      return null;
    }
  }

  Future<void> toggleCamera() async {
    if (_isRecording) return;
    if (Platform.isAndroid) {
      if (_isInitializing || !_isCameraInitialized) return;
      final previous = _currentDirection;
      final next = previous == CameraLensDirection.front
          ? CameraLensDirection.back : CameraLensDirection.front;
      _isInitializing = true;
      _isCameraInitialized = false;
      _cameraError = null;
      notifyListeners();
      try {
        await const MethodChannel('snapshot_pro/camera').invokeMethod<bool>(
          'setLens',
          {'direction': next == CameraLensDirection.front ? 'front' : 'back'},
        );
        _currentDirection = next;
        _flashMode = FlashMode.off;
        _isCameraInitialized = true;
      } on PlatformException catch (error) {
        _currentDirection = previous;
        _isCameraInitialized = false;
        _cameraError = error.message ?? 'تعذر تبديل الكاميرا. أعد المحاولة.';
      } finally {
        _isInitializing = false;
        if (!_disposed) notifyListeners();
      }
      return;
    }
    if (_isInitializing) return;
    final next = _currentDirection == CameraLensDirection.front
        ? CameraLensDirection.back : CameraLensDirection.front;
    await initializeCamera(next, force: true);
  }

  Future<void> focusOnPoint(Offset normalizedPoint) async {
    if (Platform.isAndroid) {
      try {
        await const MethodChannel('snapshot_pro/camera').invokeMethod<bool>(
          'focus',
          {
            'x': normalizedPoint.dx.clamp(0.0, 1.0).toDouble(),
            'y': normalizedPoint.dy.clamp(0.0, 1.0).toDouble(),
          },
        );
      } on PlatformException catch (error) {
        // Focus/metering is optional and CameraX may cancel an older request
        // when a newer tap arrives. Never surface this as a camera startup error.
        debugPrint('Camera focus request skipped: ${error.message ?? error.code}');
      }
      return;
    }
    final controller = _cameraController;
    if (controller == null || !controller.value.isInitialized) return;
    final point = Offset(normalizedPoint.dx.clamp(0.0, 1.0).toDouble(), normalizedPoint.dy.clamp(0.0, 1.0));
    try {
      await controller.setFocusPoint(point);
      await controller.setFocusMode(FocusMode.auto);
    } on CameraException {}
  }

  Future<void> toggleFlash() async {
    if (Platform.isAndroid) {
      if (!_isCameraInitialized) return;
      final next = switch (_flashMode) {
        FlashMode.off => FlashMode.auto,
        FlashMode.auto => FlashMode.always,
        FlashMode.always => FlashMode.torch,
        FlashMode.torch => FlashMode.off,
      };
      final mode = switch (next) {
        FlashMode.off => 'off',
        FlashMode.auto => 'auto',
        FlashMode.always => 'always',
        FlashMode.torch => 'torch',
      };
      try {
        await const MethodChannel('snapshot_pro/camera')
            .invokeMethod<bool>('setFlash', {'mode': mode});
        _flashMode = next;
        notifyListeners();
      } on PlatformException catch (error) {
        _cameraError = error.message ?? 'تعذر تغيير الفلاش.';
        notifyListeners();
      }
      return;
    }
    final controller = _cameraController;
    if (controller == null || !controller.value.isInitialized) return;
    final next = switch (_flashMode) {
      FlashMode.off => FlashMode.auto,
      FlashMode.auto => FlashMode.always,
      FlashMode.always => FlashMode.torch,
      FlashMode.torch => FlashMode.off,
    };
    try {
      await controller.setFlashMode(next);
      _flashMode = next;
      notifyListeners();
    } on CameraException catch (error) {
      _cameraError = _friendlyCameraError(error);
      notifyListeners();
    }
  }

  void setBeautyLevel(double level) {
    _beautyLevel = level.clamp(0.0, 1.0).toDouble();
    notifyListeners();
  }

  void toggleGrid() {
    _gridEnabled = !_gridEnabled;
    notifyListeners();
  }

  void setTimerSeconds(int seconds) {
    _timerSeconds = seconds.clamp(0, 10).toInt();
    notifyListeners();
  }

  void setFilter(String filter) {
    if (_currentFilter == filter) return;
    // Android preview filters are composed by Flutter above the CameraX view.
    // Avoid sending filter taps into a native GL graph while the camera is open.
    _currentFilter = filter;
    notifyListeners();
  }

  Future<bool> setAudioEnabled(bool enabled) async {
    if (_audioEnabled == enabled) return true;
    if (enabled) {
      final permission = await Permission.microphone.request();
      if (!permission.isGranted) {
        _cameraError = 'تم رفض إذن الميكروفون. يمكنك التسجيل بصوت مغلق أو تفعيل الإذن من إعدادات التطبيق.';
        notifyListeners();
        return false;
      }
    }
    _audioEnabled = enabled;
    if (!Platform.isAndroid && _isCameraInitialized) {
      await initializeCamera(_currentDirection, force: true);
    }
    notifyListeners();
    return true;
  }

  Future<void> setVideoQuality(String quality) async {
    if (_isRecording || !const ['SD', 'HD', 'FHD'].contains(quality)) return;
    if (Platform.isAndroid) {
      try {
        await const MethodChannel('snapshot_pro/camera')
            .invokeMethod<bool>('setVideoQuality', {'quality': quality});
      } on PlatformException catch (error) {
        _cameraError = error.message ?? 'تعذر تغيير جودة الفيديو.';
        notifyListeners();
        return;
      }
    }
    _videoQuality = quality;
    notifyListeners();
  }

  Future<bool> startVideoRecording() async {
    if (!_isCameraInitialized || _isRecording) return false;
    try {
      if (Platform.isAndroid) {
        await const MethodChannel('snapshot_pro/camera').invokeMethod<String>(
          'startRecording',
          {'audioEnabled': _audioEnabled},
        );
      } else {
        final controller = _cameraController;
        if (controller == null || !controller.value.isInitialized) return false;
        await controller.startVideoRecording();
      }
      _isRecording = true;
      _cameraError = null;
      notifyListeners();
      return true;
    } catch (error) {
      _cameraError = 'تعذر بدء تسجيل الفيديو: $error';
      notifyListeners();
      return false;
    }
  }

  Future<XFile?> stopVideoRecording() async {
    if (!_isRecording) return null;
    try {
      XFile? file;
      if (Platform.isAndroid) {
        final path = await const MethodChannel('snapshot_pro/camera')
            .invokeMethod<String>('stopRecording');
        if (path != null) file = XFile(path);
      } else {
        final controller = _cameraController;
        if (controller != null && controller.value.isRecordingVideo) {
          file = await controller.stopVideoRecording();
        }
      }
      _isRecording = false;
      notifyListeners();
      return file;
    } catch (error) {
      _isRecording = false;
      _cameraError = 'تعذر إنهاء تسجيل الفيديو: $error';
      notifyListeners();
      return null;
    }
  }

  Future<void> disposeCamera() async {
    if (Platform.isAndroid) return; // CameraX is lifecycle-bound to the native preview view.
    final controller = _cameraController;
    _cameraController = null;
    _isCameraInitialized = false;
    _isRecording = false;
    if (!_disposed) notifyListeners();
    try { await controller?.dispose(); } catch (_) {}
  }

  @override
  void dispose() {
    _disposed = true;
    if (Platform.isAndroid) {
      const MethodChannel('snapshot_pro/camera').invokeMethod<void>('dispose').catchError((_) {});
    }
    final controller = _cameraController;
    _cameraController = null;
    _isCameraInitialized = false;
    controller?.dispose();
    super.dispose();
  }
}
