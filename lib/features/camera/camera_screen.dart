import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:camera/camera.dart';
import 'package:snapshot_pro/core/engines/image_effect_engine.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:provider/provider.dart';
import 'package:snapshot_pro/core/providers/camera_provider.dart';
import 'package:snapshot_pro/core/providers/app_provider.dart';
import 'package:snapshot_pro/core/utils/sound_manager.dart';
import 'package:snapshot_pro/features/camera/widgets/bottom_control_bar.dart';
import 'package:snapshot_pro/l10n/app_localizations.dart';

Future<String> _processPhotoInBackground(Map<String, Object?> args) {
  return const ImageEffectEngine().process(
    inputPath: args['inputPath']! as String,
    filterId: args['filterId']! as String,
    beauty: args['beauty']! as double,
    templateId: args['templateId'] as String?,
    stickerId: args['stickerId'] as String?,
    effectId: args['effectId'] as String?,
    filterStrength: args['filterStrength'] as double? ?? 1.0,
    effectStrength: args['effectStrength'] as double? ?? 1.0,
    stickerX: args['stickerX'] as double?,
    stickerY: args['stickerY'] as double?,
    stickerSizeRatio: args['stickerSizeRatio'] as double?,
  );
}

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
  DateTime? _lastFocusTapAt;
  Timer? _captureHoldTimer;
  bool _captureHoldTriggered = false;
  bool _capturePressWasRecording = false;
  bool _capturePressBlocked = false;
  bool _videoStartInProgress = false;
  bool _videoStopInProgress = false;
  final Stopwatch _recordingStopwatch = Stopwatch();
  bool _quickMenuOpen = false;
  int? _countdownValue;
  bool _captureInProgress = false;
  bool _processingPhoto = false;
  bool _composingVideo = false;
  Timer? _menuAutoCloseTimer;
  Timer? _recordingTimer;
  int _recordingSeconds = 0;
  bool _recordingBlinkVisible = true;
  bool _selfieFlashEnabled = false;
  int _selfieFlashLevel = 4;
  String _selfieFlashStyle = 'circular';
  Color _selfieFlashColor = const Color(0xFFFFEDB5);
  final GlobalKey _cameraPreviewKey = GlobalKey();
  String? _selectedTemplate;
  String? _selectedSticker;
  String? _selectedEffect;
  StreamSubscription<dynamic>? _faceSubscription;
  Map<String, dynamic>? _trackedFace;
  String? _backgroundMusicPath;
  String? _backgroundMusicName;
  double _musicVolume = 0.35;
  double _filterStrength = 1.0;
  double _effectStrength = 1.0;
  Timer? _timestampTimer;
  DateTime _timestampNow = DateTime.now();
  int _recordingStartMillis = 0;
  final List<Map<String, double>> _videoFaceSamples = <Map<String, double>>[];
  int _lastVideoFaceSampleMs = -1000;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _timestampTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted && _isTimestampTemplate(_selectedTemplate)) {
        setState(() => _timestampNow = DateTime.now());
      }
    });
    _shutterAnimation = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 300),
    );
    _flashAnimation = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 150),
    );
    if (!Platform.isAndroid) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _initializeCamera();
      });
    }
  }

  void _subscribeToFaceTracking() {
    _faceSubscription?.cancel();
    _faceSubscription = const EventChannel('snapshot_pro/faces')
        .receiveBroadcastStream()
        .listen((dynamic event) {
      if (!mounted || event is! Map) return;
      final rawFaces = event['faces'];
      final faces = rawFaces is List ? rawFaces : const [];
      final face = faces.isNotEmpty && faces.first is Map ? faces.first as Map : null;
      if (face != null && context.read<CameraProvider>().isRecording) {
        _recordVideoFaceSample(face, event);
      }
      setState(() {
        _trackedFace = face == null
            ? null
            : <String, dynamic>{
                'face': Map<String, dynamic>.from(face),
                'imageWidth': (event['imageWidth'] as num?)?.toDouble() ?? 0,
                'imageHeight': (event['imageHeight'] as num?)?.toDouble() ?? 0,
              };
      });
    }, onError: (Object error) {
      debugPrint('Face tracking stream error: $error');
    });
  }

  void _recordVideoFaceSample(Map face, dynamic event) {
    if (_selectedSticker == null || event is! Map) return;
    final frameWidth = (event['imageWidth'] as num?)?.toDouble() ?? 0;
    final frameHeight = (event['imageHeight'] as num?)?.toDouble() ?? 0;
    if (frameWidth <= 0 || frameHeight <= 0) return;
    final left = (face['left'] as num?)?.toDouble() ?? 0;
    final right = (face['right'] as num?)?.toDouble() ?? 0;
    final top = (face['top'] as num?)?.toDouble() ?? 0;
    final width = (right - left) / frameWidth;
    if (width <= 0 || width >= .9) return;
    final elapsed = _recordingStopwatch.elapsedMilliseconds;
    if (elapsed - _lastVideoFaceSampleMs < 80) return;
    _lastVideoFaceSampleMs = elapsed;
    _videoFaceSamples.add(<String, double>{
      'timeMs': elapsed.toDouble(),
      'centerX': ((left + right) / 2 / frameWidth).clamp(0.0, 1.0).toDouble(),
      'top': (top / frameHeight).clamp(0.0, 1.0).toDouble(),
      'width': width.clamp(.02, .9).toDouble(),
      'roll': (face['roll'] as num?)?.toDouble() ?? 0,
      'yaw': (face['yaw'] as num?)?.toDouble() ?? 0,
    });
    if (_videoFaceSamples.length > 6000) {
      _videoFaceSamples.removeRange(0, _videoFaceSamples.length - 6000);
    }
  }

  void _onNativeCameraViewCreated(int viewId) {
    if (!mounted || !Platform.isAndroid) return;
    // Register the face EventChannel only after the native PlatformView has
    // installed its handler; subscribing in initState races native setup.
    _subscribeToFaceTracking();
    _initializeCamera(force: true).then((_) {
      if (mounted) _syncNativePreviewLook(context.read<CameraProvider>());
    });
  }

  void _syncNativePreviewLook(CameraProvider provider) {
    if (!Platform.isAndroid) return;
    const MethodChannel('snapshot_pro/camera').invokeMethod<bool>(
      'setPreviewLook',
      {
        'filterId': provider.currentFilter,
        'effectId': _selectedEffect ?? 'none',
        'filterStrength': _filterStrength,
        'effectStrength': _effectStrength,
        'filterStrength': _filterStrength,
        'effectStrength': _effectStrength,
      },
    ).catchError((Object error) {
      debugPrint('Native preview effect could not be applied: $error');
      return false;
    });
  }

  Future<void> _initializeCamera({bool force = false}) async {
    if (!mounted) return;
    final provider = context.read<CameraProvider>();
    await provider.initializeCamera(provider.currentDirection, force: force);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _shutterAnimation.dispose();
    _flashAnimation.dispose();
    _menuAutoCloseTimer?.cancel();
    _recordingTimer?.cancel();
    _timestampTimer?.cancel();
    _captureHoldTimer?.cancel();
    const MethodChannel('snapshot_pro/media').invokeMethod<void>('stopBackgroundMusic').catchError((_) {});
    _recordingStopwatch.stop();
    _faceSubscription?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!mounted) return;
    final provider = context.read<CameraProvider>();
    if (state == AppLifecycleState.inactive || state == AppLifecycleState.paused) {
      provider.disposeCamera();
    } else if (state == AppLifecycleState.resumed) {
      _initializeCamera(force: true);
    }
  }



  Future<void> _openGallery() async {
    if (!Platform.isAndroid) return;
    try {
      await const MethodChannel('snapshot_pro/media').invokeMethod<bool>('openGallery');
    } on PlatformException catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('تعذر فتح المعرض: ${error.message ?? 'خطأ غير معروف'}')),
      );
    }
  }

  Future<void> _showBeautySheet() async {
    final provider = context.read<CameraProvider>();
    final isArabic = AppLocalizations.of(context).locale.languageCode == 'ar';
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: const Color(0xFF202020),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (sheetContext) => StatefulBuilder(
        builder: (context, setSheetState) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(22),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Text(isArabic ? 'تجميل البشرة' : 'Skin beauty',
                style: const TextStyle(color: Colors.white, fontSize: 18,
                  fontWeight: FontWeight.bold)),
              const SizedBox(height: 12),
              Text(isArabic ? 'نعومة البشرة' : 'Skin smoothing',
                style: const TextStyle(color: Colors.white70)),
              Slider(
                value: provider.beautyLevel,
                min: 0, max: 1,
                activeColor: const Color(0xFFFFFC00),
                onChanged: (value) {
                  provider.setBeautyLevel(value);
                  setSheetState(() {});
                },
              ),
              Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                Text(isArabic ? 'إيقاف' : 'Off',
                  style: const TextStyle(color: Colors.white54)),
                Text('${(provider.beautyLevel * 100).round()}%',
                  style: const TextStyle(color: Colors.white)),
                Text(isArabic ? 'قوي' : 'Strong',
                  style: const TextStyle(color: Colors.white54)),
              ]),
              const SizedBox(height: 8),
            ]),
          ),
        ),
      ),
    );
  }

  Future<void> _showToolSheet(String tool) async {
    final provider = context.read<CameraProvider>();
    final isArabic = AppLocalizations.of(context).locale.languageCode == 'ar';
    if (provider.isRecording) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(isArabic
            ? 'أوقف التسجيل أولاً لتغيير الفلاتر أو القوالب أو الملصقات أو المؤثرات.'
            : 'Stop recording before changing filters, frames, stickers or effects.'),
      ));
      return;
    }
    final Map<String, List<Map<String, String>>> choices = {
      'filters': [
        {'id':'original','icon':'◯','ar':'الأصلي','en':'Original'},
        {'id':'natural','icon':'🌿','ar':'طبيعي','en':'Natural'},
        {'id':'vintage','icon':'📷','ar':'كلاسيكي','en':'Vintage'},
        {'id':'bw','icon':'◐','ar':'أبيض وأسود','en':'B&W'},
        {'id':'warm','icon':'☀️','ar':'دافئ','en':'Warm'},
        {'id':'cool','icon':'❄️','ar':'بارد','en':'Cool'},
        {'id':'vivid','icon':'🌈','ar':'حيوي','en':'Vivid'},
        {'id':'soft','icon':'✨','ar':'ناعم','en':'Soft'},
        {'id':'dramatic','icon':'🌙','ar':'درامي','en':'Dramatic'},
        {'id':'retro','icon':'🎞️','ar':'ريترو','en':'Retro'},
        {'id':'sepia','icon':'🟤','ar':'سيبيا','en':'Sepia'},
        {'id':'rose','icon':'🌸','ar':'وردي','en':'Rose'},
        {'id':'teal','icon':'🩵','ar':'تركواز','en':'Teal'},
        {'id':'pastel','icon':'🫧','ar':'باستيل','en':'Pastel'},
        {'id':'cinematic','icon':'🎬','ar':'سينمائي','en':'Cinematic'},
        {'id':'sunset','icon':'🌇','ar':'غروب','en':'Sunset'},
        {'id':'emerald','icon':'💚','ar':'زمردي','en':'Emerald'},
        {'id':'lavender','icon':'💜','ar':'لافندر','en':'Lavender'},
        {'id':'midnight','icon':'🌌','ar':'منتصف الليل','en':'Midnight'},
      ],
      'templates': [
        {'id':'none','icon':'□','ar':'بدون قالب','en':'No frame'},
        {'id':'classic','icon':'▣','ar':'إطار كلاسيكي','en':'Classic frame'},
        {'id':'gold','icon':'✧','ar':'إطار ذهبي','en':'Gold frame'},
        {'id':'film','icon':'▤','ar':'شريط سينمائي','en':'Film frame'},
        {'id':'instant','icon':'▢','ar':'صورة فورية','en':'Instant photo'},
        {'id':'polaroid','icon':'📸','ar':'بولارويد','en':'Polaroid'},
        {'id':'neon','icon':'💠','ar':'نيون','en':'Neon frame'},
        {'id':'minimal','icon':'⬜','ar':'إطار بسيط','en':'Minimal frame'},
        {'id':'corner_gold','icon':'✣','ar':'زوايا ذهبية','en':'Gold corners'},
        {'id':'white_frame','icon':'▢','ar':'إطار أبيض','en':'White frame'},
        {'id':'date_stamp','icon':'📅','ar':'التاريخ','en':'Date stamp'},
        {'id':'time_stamp','icon':'🕒','ar':'الوقت','en':'Time stamp'},
        {'id':'weekday_stamp','icon':'📆','ar':'اليوم','en':'Weekday stamp'},
        {'id':'datetime_stamp','icon':'🗓️','ar':'التاريخ والوقت واليوم','en':'Date + time + day'},
      ],
      'effects': [
        {'id':'none','icon':'○','ar':'بدون مؤثر','en':'No effect'},
        {'id':'vignette','icon':'🌑','ar':'تظليل الأطراف','en':'Vignette'},
        {'id':'grain','icon':'🎞️','ar':'حبيبات فيلم','en':'Film grain'},
        {'id':'fade','icon':'🌫️','ar':'باهت','en':'Fade'},
        {'id':'glow','icon':'✨','ar':'توهج ناعم','en':'Soft glow'},
        {'id':'matte','icon':'🪶','ar':'مطفي','en':'Matte'},
        {'id':'sunlight','icon':'🌅','ar':'ضوء الشمس','en':'Sunlight'},
        {'id':'dreamy','icon':'💫','ar':'حالم','en':'Dreamy'},
        {'id':'noir','icon':'🎭','ar':'نوار','en':'Noir'},
        {'id':'bloom','icon':'🌼','ar':'بلوم','en':'Bloom'},
        {'id':'light_leak','icon':'🌤️','ar':'تسرب ضوئي','en':'Light leak'},
        {'id':'frost','icon':'❄️','ar':'صقيع ناعم','en':'Soft frost'},
      ],
      'stickers': [
        {'id':'none','icon':'○','ar':'بدون ملصق','en':'No sticker'},
        {'id':'🐱','icon':'🐱','ar':'قطة','en':'Cat'},
        {'id':'🐶','icon':'🐶','ar':'كلب','en':'Dog'},
        {'id':'🐰','icon':'🐰','ar':'أرنب','en':'Rabbit'},
        {'id':'🐼','icon':'🐼','ar':'باندا','en':'Panda'},
        {'id':'❤️','icon':'❤️','ar':'قلب','en':'Heart'},
        {'id':'⭐','icon':'⭐','ar':'نجمة','en':'Star'},
        {'id':'🦋','icon':'🦋','ar':'فراشة','en':'Butterfly'},
        {'id':'🌈','icon':'🌈','ar':'قوس قزح','en':'Rainbow'},
        {'id':'🌻','icon':'🌻','ar':'عباد الشمس','en':'Sunflower'},
        {'id':'💎','icon':'💎','ar':'ماسة','en':'Diamond'},
        {'id':'🎀','icon':'🎀','ar':'فيونكة','en':'Bow'},
        {'id':'🦊','icon':'🦊','ar':'ثعلب','en':'Fox'},
        {'id':'🐸','icon':'🐸','ar':'ضفدع','en':'Frog'},
        {'id':'🌙','icon':'🌙','ar':'هلال','en':'Moon'},
      ],
    };
    final title = tool == 'filters'
        ? (isArabic ? 'الفلاتر' : 'Filters')
        : tool == 'templates'
            ? (isArabic ? 'القوالب' : 'Templates')
            : tool == 'effects'
                ? (isArabic ? 'المؤثرات' : 'Effects')
                : (isArabic ? 'الملصقات' : 'Stickers');
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: const Color(0xFF202020),
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (sheetContext) => StatefulBuilder(
        builder: (sheetContext, refreshSheet) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 18, 18, 28),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Container(width: 42, height: 4, decoration: BoxDecoration(
              color: Colors.white38, borderRadius: BorderRadius.circular(4))),
            const SizedBox(height: 16),
            Text(title, style: const TextStyle(color: Colors.white,
              fontSize: 18, fontWeight: FontWeight.bold)),
            const SizedBox(height: 18),
            ConstrainedBox(
              constraints: BoxConstraints(maxHeight: MediaQuery.of(sheetContext).size.height * .62),
              child: SingleChildScrollView(
                child: GridView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: choices[tool]!.length,
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 4, mainAxisSpacing: 12, crossAxisSpacing: 10,
                    childAspectRatio: 0.9),
                  itemBuilder: (context, index) {
                final item = choices[tool]![index];
                final selected = tool == 'filters'
                    ? provider.currentFilter == item['id']
                    : tool == 'templates'
                        ? (_selectedTemplate ?? 'none') == item['id']
                        : tool == 'effects'
                            ? (_selectedEffect ?? 'none') == item['id']
                            : (_selectedSticker ?? 'none') == item['id'];
                return InkWell(
                  borderRadius: BorderRadius.circular(14),
                  onTap: () async {
                    if (tool == 'filters') {
                      provider.setFilter(item['id']!);
                      _syncNativePreviewLook(provider);
                    } else if (tool == 'templates') {
                      setState(() {
                        _selectedTemplate = item['id'] == 'none' ? null : item['id'];
                        if (_isTimestampTemplate(_selectedTemplate)) _timestampNow = DateTime.now();
                      });
                    } else if (tool == 'effects') {
                      setState(() => _selectedEffect =
                          item['id'] == 'none' ? null : item['id']);
                      _syncNativePreviewLook(provider);
                    } else {
                      setState(() => _selectedSticker =
                          item['id'] == 'none' ? null : item['id']);
                    }
                    if (mounted) Navigator.pop(sheetContext);
                  },
                  child: Container(
                    decoration: BoxDecoration(
                      color: selected ? const Color(0xFFFFFC00).withOpacity(.22)
                          : Colors.white10,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: selected
                          ? const Color(0xFFFFFC00) : Colors.white24,
                          width: selected ? 2 : 1)),
                    child: Column(mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(item['icon']!, style: const TextStyle(fontSize: 27)),
                        const SizedBox(height: 7),
                        Text(isArabic ? item['ar']! : item['en']!,
                          textAlign: TextAlign.center,
                          style: const TextStyle(color: Colors.white, fontSize: 10)),
                      ]),
                  ),
                );
                  },
                ),
              ),
              ),
              if (tool == 'filters' || tool == 'effects') ...[
                const SizedBox(height: 18),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(isArabic ? 'شدة التأثير' : 'Effect intensity',
                      style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600)),
                    Text('${(((tool == 'filters' ? _filterStrength : _effectStrength) * 100).round())}%',
                      style: const TextStyle(color: Color(0xFFFFFC00), fontWeight: FontWeight.bold)),
                  ],
                ),
                const SizedBox(height: 8),
                SizedBox(height: 58, width: double.infinity,
                  child: CustomPaint(painter: _IntensityCurvePainter(
                    tool == 'filters' ? _filterStrength : _effectStrength))),
                Slider(
                  value: tool == 'filters' ? _filterStrength : _effectStrength,
                  min: 0, max: 1,
                  activeColor: const Color(0xFFFFFC00),
                  inactiveColor: Colors.white24,
                  onChanged: (value) => setState(() {
                    if (tool == 'filters') { _filterStrength = value; }
                    else { _effectStrength = value; }
                    _syncNativePreviewLook(provider);
                    refreshSheet(() {});
                  }),
                ),
              ],
            ),
          ]),
        ),
        ),
      ),
    );
  }

  void _onTapToFocus(TapDownDetails details) {
    final now = DateTime.now();
    if (_lastFocusTapAt != null &&
        now.difference(_lastFocusTapAt!) < const Duration(milliseconds: 350)) {
      return;
    }
    _lastFocusTapAt = now;
    final renderObject = _cameraPreviewKey.currentContext?.findRenderObject();
    final size = renderObject is RenderBox
        ? renderObject.size
        : MediaQuery.sizeOf(context);
    setState(() {
      _focusPoint = details.localPosition;
      _showFocusIndicator = true;
    });
    final provider = context.read<CameraProvider>();
    // Focus is best-effort: a canceled metering request must never replace
    // the live preview with a camera error screen.
    provider.focusOnPoint(Offset(
      (details.localPosition.dx / size.width).clamp(0.0, 1.0).toDouble(),
      (details.localPosition.dy / size.height).clamp(0.0, 1.0).toDouble(),
    ));
    SoundManager.playFocusSound();
    Future.delayed(const Duration(seconds: 2), () {
      if (mounted) setState(() => _showFocusIndicator = false);
    });
  }

  Future<void> _toggleRecordingAudio() async {
    final provider = context.read<CameraProvider>();
    final enabled = await provider.setAudioEnabled(!provider.audioEnabled);
    if (!mounted) return;
    if (!enabled) {
      final isArabic = AppLocalizations.of(context).locale.languageCode == 'ar';
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(isArabic
            ? 'تعذر تفعيل الميكروفون؛ يمكنك متابعة التسجيل بلا صوت.'
            : 'Microphone permission was not granted; silent recording remains available.'),
      ));
    }
  }

  // A short press takes a photo. Holding the shutter for five seconds
  // starts video; recording then continues until the next shutter tap.
  void _onCapturePressDown() {
    final provider = context.read<CameraProvider>();
    if (_videoStartInProgress || _videoStopInProgress) {
      _capturePressBlocked = true;
      return;
    }
    _capturePressBlocked = false;
    if (!provider.isCameraInitialized || _captureInProgress || _processingPhoto) return;
    _capturePressWasRecording = provider.isRecording;
    _captureHoldTriggered = false;
    _captureHoldTimer?.cancel();
    if (_capturePressWasRecording) return;
    _captureHoldTimer = Timer(const Duration(seconds: 5), () {
      if (!mounted || _capturePressWasRecording) return;
      _captureHoldTriggered = true;
      _startVideoRecording();
    });
  }

  Future<void> _onCapturePressUp() async {
    if (_capturePressBlocked) {
      _capturePressBlocked = false;
      return;
    }
    _captureHoldTimer?.cancel();
    if (_capturePressWasRecording) {
      _capturePressWasRecording = false;
      await _stopVideoRecordingAndSave();
      return;
    }
    if (_captureHoldTriggered) return;
    await _takePhoto();
  }

  void _onCapturePressCancel() {
    _captureHoldTimer?.cancel();
    _capturePressWasRecording = false;
    _capturePressBlocked = false;
    // A canceled pointer gesture must not unexpectedly take a photo.
  }

  Future<void> _startVideoRecording() async {
    final provider = context.read<CameraProvider>();
    if (_videoStartInProgress || _videoStopInProgress || provider.isRecording) return;
    _videoStartInProgress = true;
    final isArabic = AppLocalizations.of(context).locale.languageCode == 'ar';
    _videoFaceSamples.clear();
    _lastVideoFaceSampleMs = -1000;
    _recordingStartMillis = DateTime.now().millisecondsSinceEpoch;
    _recordingStopwatch
      ..stop()
      ..reset()
      ..start();
    final started = await provider.startVideoRecording();
    _videoStartInProgress = false;
    if (!mounted) return;
    if (!started) {
      _recordingStopwatch
        ..stop()
        ..reset();
      _videoFaceSamples.clear();
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(provider.cameraError ??
            (isArabic ? 'تعذر بدء تسجيل الفيديو' : 'Could not start video recording')),
      ));
      return;
    }
    if (_backgroundMusicPath != null && Platform.isAndroid) {
      unawaited(const MethodChannel('snapshot_pro/media').invokeMethod<bool>(
        'startBackgroundMusic',
        {'path': _backgroundMusicPath, 'volume': _musicVolume},
      ).catchError((Object error) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text((isArabic ? 'تعذر تشغيل الموسيقى: ' : 'Could not play music: ') +
                error.toString()),
          ));
        }
        return false;
      }));
    }
    _recordingTimer?.cancel();
    setState(() {
      _recordingSeconds = 0;
      _recordingBlinkVisible = true;
    });
    _recordingTimer = Timer.periodic(const Duration(milliseconds: 250), (timer) {
      if (!mounted || !provider.isRecording) {
        timer.cancel();
        return;
      }
      final elapsed = _recordingStopwatch.elapsed.inSeconds;
      setState(() {
        _recordingSeconds = elapsed;
        _recordingBlinkVisible = (DateTime.now().millisecondsSinceEpoch ~/ 500).isEven;
      });
    });
  }

  Future<void> _stopVideoRecordingAndSave() async {
    final provider = context.read<CameraProvider>();
    if (_videoStopInProgress || _videoStartInProgress || !provider.isRecording) return;
    _videoStopInProgress = true;
    final isArabic = AppLocalizations.of(context).locale.languageCode == 'ar';
    _recordingTimer?.cancel();
    _recordingStopwatch.stop();
    final video = await provider.stopVideoRecording();
    _videoStopInProgress = false;
    if (!mounted) return;
    setState(() {
      _recordingSeconds = 0;
      _recordingBlinkVisible = true;
    });
    if (video == null) {
      await const MethodChannel('snapshot_pro/media').invokeMethod<void>('stopBackgroundMusic').catchError((_) {});
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(provider.cameraError ??
            (isArabic ? 'فشل حفظ تسجيل الفيديو' : 'Video recording failed')),
      ));
      return;
    }
    var finalVideoPath = video.path;
    if (Platform.isAndroid) {
      await const MethodChannel('snapshot_pro/media').invokeMethod<void>('stopBackgroundMusic').catchError((_) {});
      final needsCreativeExport =
          (_backgroundMusicPath != null && _musicVolume > 0) ||
          _isTimestampTemplate(_selectedTemplate) ||
          (_selectedTemplate != null && !_isTimestampTemplate(_selectedTemplate)) ||
          _selectedSticker != null ||
          _selectedEffect != null ||
          (provider.currentFilter != 'natural' && provider.currentFilter != 'original');
      if (needsCreativeExport) {
        try {
          if (mounted) setState(() => _composingVideo = true);
          finalVideoPath = await const MethodChannel('snapshot_pro/media').invokeMethod<String>(
            'composeVideo',
            {
              'videoPath': video.path,
              'musicPath': _backgroundMusicPath,
              'musicVolume': _musicVolume,
              'timestampTemplate': _isTimestampTemplate(_selectedTemplate) ? _selectedTemplate : null,
              'language': AppLocalizations.of(context).locale.languageCode,
              'recordingStartMillis': _recordingStartMillis,
              'filterId': provider.currentFilter,
              'effectId': _selectedEffect,
        'filterStrength': _filterStrength,
        'effectStrength': _effectStrength,
           'filterStrength': _filterStrength,
           'effectStrength': _effectStrength,
              'frameTemplateId': (_selectedTemplate != null && !_isTimestampTemplate(_selectedTemplate))
                  ? _selectedTemplate : null,
              'stickerId': _selectedSticker,
              'faceSamples': _videoFaceSamples,
            },
          ) ?? video.path;
        } on PlatformException catch (error) {
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text((isArabic ? 'تعذر دمج الموسيقى/القالب، سيتم حفظ الفيديو الأصلي: ' : 'Video mix failed; saving original: ') +
                (error.message ?? error.code)),
          ));
          finalVideoPath = video.path;
        } finally {
          if (mounted) setState(() => _composingVideo = false);
        }
      }
    }
    if (Platform.isAndroid) {
      try {
        final sdk = await const MethodChannel('snapshot_pro/media')
            .invokeMethod<int>('getSdkInt') ?? 0;
        if (sdk > 0 && sdk < 29) {
          final permission = await Permission.storage.request();
          if (!permission.isGranted) {
            throw PlatformException(
              code: 'STORAGE_PERMISSION_DENIED',
              message: isArabic
                  ? 'يجب السماح بالوصول إلى مساحة التخزين لحفظ الفيديو.'
                  : 'Storage permission is required to save this video.',
            );
          }
        }
        await const MethodChannel('snapshot_pro/media').invokeMethod<String>(
          'saveVideo',
          <String, Object>{'path': finalVideoPath},
        );
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(isArabic
              ? 'تم حفظ الفيديو في معرض الصور'
              : 'Video saved to Gallery'),
        ));
      } on PlatformException catch (error) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text((isArabic ? 'اكتمل التسجيل لكن تعذر الحفظ في المعرض: ' : 'Video recorded, but Gallery save failed: ') +
              (error.message ?? 'Unknown error')),
        ));
      }
    } else {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text((isArabic ? 'تم حفظ الفيديو: ' : 'Video saved: ') + finalVideoPath),
      ));
    }
  }

  Future<void> _takePhoto() async {
    final provider = context.read<CameraProvider>();
    if (_captureInProgress || !provider.isCameraInitialized || provider.isRecording) return;
    _captureInProgress = true;
    try {
      final seconds = provider.timerSeconds;
      if (seconds > 0) {
        for (var remaining = seconds; remaining > 0; remaining--) {
          if (!mounted || !provider.isCameraInitialized) return;
          setState(() => _countdownValue = remaining);
          await Future.delayed(const Duration(seconds: 1));
        }
      }
      if (!mounted || !provider.isCameraInitialized) return;
      if (mounted) setState(() => _countdownValue = null);
      _shutterAnimation.forward(from: 0);
      _flashAnimation.forward(from: 0);
      SoundManager.playShutterSound();
      final XFile? photo = await provider.takePicture();
      if (photo == null || !mounted) return;
      try {
        // Show explicit feedback while the CPU image pipeline runs off the UI
        // isolate; this keeps the camera screen responsive on slower phones.
        if (mounted) setState(() => _processingPhoto = true);
        final tracked = _trackedFace;
        final trackedFace = tracked?['face'] as Map<String, dynamic>?;
        final frameWidth = (tracked?['imageWidth'] as num?)?.toDouble() ?? 0;
        final frameHeight = (tracked?['imageHeight'] as num?)?.toDouble() ?? 0;
        final faceLeft = (trackedFace?['left'] as num?)?.toDouble() ?? 0;
        final faceRight = (trackedFace?['right'] as num?)?.toDouble() ?? 0;
        final faceTop = (trackedFace?['top'] as num?)?.toDouble() ?? 0;
        final faceWidthRatio = frameWidth > 0 ? (faceRight - faceLeft) / frameWidth : 0.0;
        final stickerAnchorValid = _selectedSticker != null && frameWidth > 0 &&
            frameHeight > 0 && faceWidthRatio > 0 && faceWidthRatio < .9;
        final stickerX = stickerAnchorValid ? (faceLeft + faceRight) / (2 * frameWidth) : null;
        final stickerY = stickerAnchorValid ? (faceTop / frameHeight) - faceWidthRatio * .0464 : null;
        var processedPath = await compute(_processPhotoInBackground, <String, Object?>{
          'inputPath': photo.path,
          'filterId': provider.currentFilter,
          'beauty': provider.beautyLevel,
          'templateId': _selectedTemplate,
          'stickerId': _selectedSticker,
          'effectId': _selectedEffect,
          'stickerX': stickerX,
          'stickerY': stickerY,
          'stickerSizeRatio': stickerAnchorValid ? faceWidthRatio * .58 : null,
        });
        if (_isTimestampTemplate(_selectedTemplate) && Platform.isAndroid) {
          final language = AppLocalizations.of(context).locale.languageCode;
          processedPath = await const MethodChannel('snapshot_pro/media')
              .invokeMethod<String>('stampPhoto', {
                'path': processedPath,
                'templateId': _selectedTemplate,
                'language': language,
              }) ?? processedPath;
        }
        if (mounted) _showPreviewScreen(processedPath);
      } catch (error) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('تعذر تطبيق المؤثرات على الصورة: $error')),
          );
          _showPreviewScreen(photo.path);
        }
      }
    } finally {
      if (mounted) {
        setState(() {
          _countdownValue = null;
          _processingPhoto = false;
        });
      }
      _captureInProgress = false;
    }
  }

  void _showPreviewScreen(String imagePath) {
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => PhotoPreviewScreen(imagePath: imagePath)),
    );
  }


  bool _isTimestampTemplate(String? id) =>
      id == 'date_stamp' || id == 'time_stamp' ||
      id == 'weekday_stamp' || id == 'datetime_stamp';

  String _timestampPreviewText() {
    final now = _timestampNow;
    final isArabic = AppLocalizations.of(context).locale.languageCode == 'ar';
    final weekdays = isArabic
        ? const ['الاثنين', 'الثلاثاء', 'الأربعاء', 'الخميس', 'الجمعة', 'السبت', 'الأحد']
        : const ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];
    final day = weekdays[now.weekday - 1];
    String localizeDigits(String value) {
      if (!isArabic) return value;
      const western = '0123456789';
      const eastern = '٠١٢٣٤٥٦٧٨٩';
      for (var i = 0; i < western.length; i++) {
        value = value.replaceAll(western[i], eastern[i]);
      }
      return value;
    }
    final date = localizeDigits('${now.day.toString().padLeft(2, '0')}/${now.month.toString().padLeft(2, '0')}/${now.year}');
    final hour = now.hour % 12 == 0 ? 12 : now.hour % 12;
    final time = localizeDigits('${hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}:${now.second.toString().padLeft(2, '0')}') + ' ${now.hour >= 12 ? (isArabic ? 'م' : 'PM') : (isArabic ? 'ص' : 'AM')}';
    switch (_selectedTemplate) {
      case 'date_stamp': return date;
      case 'time_stamp': return time;
      case 'weekday_stamp': return day;
      default: return '$day  •  $date\n$time';
    }
  }

  Widget _buildTimestampPreview() => Text(
    _timestampPreviewText(),
    textAlign: TextAlign.center,
    style: const TextStyle(
      color: Colors.white, fontSize: 15, height: 1.28, letterSpacing: .7,
      fontWeight: FontWeight.w600, fontFamily: 'sans-serif',
      shadows: [
        Shadow(color: Color(0xB8000000), blurRadius: 10, offset: Offset(0, 2)),
        Shadow(color: Color(0x66000000), blurRadius: 2, offset: Offset(0, 1)),
      ],
    ),
  );

  Future<void> _showMusicSheet() async {
    if (!Platform.isAndroid) return;
    final provider = context.read<CameraProvider>();
    final isArabic = AppLocalizations.of(context).locale.languageCode == 'ar';
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: const Color(0xFF202020),
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (sheetContext) => StatefulBuilder(
        builder: (context, refreshSheet) => SafeArea(
          child: Padding(
            padding: EdgeInsets.fromLTRB(20, 20, 20,
              MediaQuery.of(context).viewInsets.bottom + 24),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Container(width: 42, height: 4,
                decoration: BoxDecoration(color: Colors.white38, borderRadius: BorderRadius.circular(4))),
              const SizedBox(height: 18),
              Row(children: [
                const Icon(Icons.music_note, color: Color(0xFFFFFC00), size: 28),
                const SizedBox(width: 10),
                Text(isArabic ? 'موسيقى الخلفية' : 'Background music',
                  style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold)),
              ]),
              const SizedBox(height: 16),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(color: Colors.white10, borderRadius: BorderRadius.circular(12)),
                child: Row(children: [
                  const Icon(Icons.audiotrack, color: Colors.white70),
                  const SizedBox(width: 10),
                  Expanded(child: Text(_backgroundMusicName ??
                    (isArabic ? 'لم يتم اختيار مقطع موسيقي' : 'No music selected'),
                    maxLines: 2, overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Colors.white))),
                  if (_backgroundMusicPath != null)
                    IconButton(
                      tooltip: isArabic ? 'إزالة' : 'Remove',
                      onPressed: provider.isRecording ? null : () {
                        setState(() { _backgroundMusicPath = null; _backgroundMusicName = null; });
                        refreshSheet(() {});
                      },
                      icon: const Icon(Icons.close, color: Colors.white70),
                    ),
                ]),
              ),
              const SizedBox(height: 12),
              SizedBox(width: double.infinity, child: FilledButton.icon(
                onPressed: provider.isRecording ? null : () async {
                  try {
                    final selected = await const MethodChannel('snapshot_pro/media')
                        .invokeMapMethod<String, dynamic>('pickMusic');
                    if (selected != null && mounted) {
                      setState(() {
                        _backgroundMusicPath = selected['path'] as String?;
                        _backgroundMusicName = selected['name'] as String?;
                      });
                      refreshSheet(() {});
                    }
                  } on PlatformException catch (error) {
                    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                      content: Text(error.message ?? (isArabic ? 'تعذر اختيار الموسيقى' : 'Could not choose music'))));
                  }
                },
                icon: const Icon(Icons.library_music),
                label: Text(isArabic ? 'اختيار أغنية من الاستديو' : 'Choose music from device'),
              )),
              const SizedBox(height: 18),
              Row(children: [
                Expanded(child: Text(isArabic ? 'مستوى صوت الموسيقى' : 'Music volume',
                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600))),
                Text('${(_musicVolume * 100).round()}%',
                  style: const TextStyle(color: Color(0xFFFFFC00), fontWeight: FontWeight.bold)),
              ]),
              Slider(
                value: _musicVolume,
                min: 0, max: 1, divisions: 20,
                activeColor: const Color(0xFFFFFC00),
                onChanged: _backgroundMusicPath == null ? null : (value) {
                  setState(() => _musicVolume = value);
                  refreshSheet(() {});
                  if (provider.isRecording) {
                    const MethodChannel('snapshot_pro/media').invokeMethod<void>(
                      'setBackgroundMusicVolume', {'volume': value}).catchError((_) {});
                  }
                },
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                activeColor: const Color(0xFFFFFC00),
                title: Text(isArabic ? 'تسجيل صوت الميكروفون مع الموسيقى' : 'Record microphone with music',
                  style: const TextStyle(color: Colors.white)),
                subtitle: Text(isArabic
                    ? 'أوقفه لتسجيل الموسيقى وحدها دون صوت الميكروفون. استخدم سماعات لتجنب التقاط مكبر الهاتف.'
                    : 'Turn off to record music without mic audio. Use headphones to prevent the phone speaker entering the mic.',
                  style: const TextStyle(color: Colors.white60, fontSize: 12)),
                value: provider.audioEnabled,
                onChanged: provider.isRecording ? null : (value) async {
                  final enabled = await provider.setAudioEnabled(value);
                  if (!enabled && mounted) {
                    ScaffoldMessenger.of(this.context).showSnackBar(SnackBar(
                      content: Text(isArabic
                        ? 'لم يتم تفعيل الميكروفون. تحقق من إذن الميكروفون في إعدادات التطبيق.'
                        : 'Microphone was not enabled. Check the app microphone permission.'),
                    ));
                  }
                  refreshSheet(() {});
                },
              ),
              if (provider.isRecording)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(isArabic ? 'لا يمكن تغيير مصدر الصوت أثناء التسجيل' : 'Audio source cannot be changed while recording',
                    style: const TextStyle(color: Colors.amber, fontSize: 12)),
                ),
            ]),
          ),
        ),
      ),
    );
  }

  Future<void> _showQuickLanguagePicker() async {
    final app = context.read<AppProvider>();
    final isArabic = AppLocalizations.of(context).locale.languageCode == 'ar';
    const languages = [
      ('ar', 'العربية'), ('en', 'English'), ('fr', 'Français'),
      ('de', 'Deutsch'), ('es', 'Español'), ('pt', 'Português'),
    ];
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: const Color(0xFF202020),
      builder: (sheetContext) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: Text(isArabic ? 'لغة التطبيق' : 'App language',
              style: const TextStyle(color: Colors.white, fontSize: 18)),
          ),
          for (final language in languages)
            ListTile(
              title: Text(language.$2, style: const TextStyle(color: Colors.white)),
              trailing: app.currentLocale.languageCode == language.$1
                  ? const Icon(Icons.check, color: Color(0xFFFFFC00)) : null,
              onTap: () {
                app.setLanguage(language.$1);
                Navigator.pop(sheetContext);
              },
            ),
        ]),
      ),
    );
  }

  Future<void> _showQuickTimerPicker(CameraProvider provider) async {
    final isArabic = AppLocalizations.of(context).locale.languageCode == 'ar';
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: const Color(0xFF202020),
      builder: (sheetContext) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: Text(isArabic ? 'مؤقت التصوير' : 'Photo timer',
              style: const TextStyle(color: Colors.white, fontSize: 18)),
          ),
          for (final seconds in [0, 3, 5, 10])
            ListTile(
              title: Text(isArabic
                  ? (seconds == 0 ? 'إيقاف' : '$seconds ثوانٍ')
                  : (seconds == 0 ? 'Off' : '$seconds seconds'),
                style: const TextStyle(color: Colors.white)),
              trailing: provider.timerSeconds == seconds
                  ? const Icon(Icons.check, color: Color(0xFFFFFC00)) : null,
              onTap: () {
                provider.setTimerSeconds(seconds);
                Navigator.pop(sheetContext);
              },
            ),
        ]),
      ),
    );
  }

  void _openQuickMenu() {
    _menuAutoCloseTimer?.cancel();
    setState(() => _quickMenuOpen = true);
    _menuAutoCloseTimer = Timer(const Duration(seconds: 4), () {
      if (mounted && _quickMenuOpen) setState(() => _quickMenuOpen = false);
    });
  }

  void _closeQuickMenu() {
    _menuAutoCloseTimer?.cancel();
    if (mounted) setState(() => _quickMenuOpen = false);
  }

  Future<void> _openShare() async {
    if (!Platform.isAndroid) return;
    try {
      await const MethodChannel('snapshot_pro/media').invokeMethod<bool>('openShare');
    } on PlatformException catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text('تعذر فتح المشاركة: ${error.message ?? 'خطأ غير معروف'}'),
      ));
    }
  }

  Future<void> _showSelfieFlashPicker() async {
    final isArabic = AppLocalizations.of(context).locale.languageCode == 'ar';
    const colors = <Color>[
      Color(0xFFBDF5FF),
      Color(0xFFFFEDB5),
      Color(0xFFFFFFFF),
    ];
    await showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: isArabic ? 'إغلاق إعدادات الفلاش' : 'Close flash settings',
      barrierColor: Colors.black26,
      transitionDuration: const Duration(milliseconds: 220),
      pageBuilder: (dialogContext, animation, secondaryAnimation) {
        return SafeArea(
          child: Align(
            alignment: Alignment.topCenter,
            child: Padding(
              padding: const EdgeInsets.only(top: 104, left: 18, right: 18),
              child: Material(
                color: Colors.transparent,
                child: StatefulBuilder(
                  builder: (context, setDialogState) => Container(
                    width: 330,
                    padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
                    decoration: BoxDecoration(
                      color: const Color(0xE91A1A1A),
                      borderRadius: BorderRadius.circular(28),
                      border: Border.all(color: Colors.white.withOpacity(.08)),
                      boxShadow: const [
                        BoxShadow(color: Colors.black45, blurRadius: 28, offset: Offset(0, 12)),
                      ],
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(isArabic ? 'الفلاش' : 'Flash',
                          style: const TextStyle(color: Colors.white, fontSize: 19, fontWeight: FontWeight.w800)),
                        const SizedBox(height: 16),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            _selfieFlashStyleChoice(
                              isArabic ? 'دائري' : 'Circular',
                              _selfieFlashStyle == 'circular',
                              () => setDialogState(() {
                                _selfieFlashStyle = 'circular';
                                setState(() {});
                              }),
                            ),
                            const SizedBox(width: 26),
                            _selfieFlashStyleChoice(
                              isArabic ? 'عادي' : 'Normal',
                              _selfieFlashStyle == 'normal',
                              () => setDialogState(() {
                                _selfieFlashStyle = 'normal';
                                setState(() {});
                              }),
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                          decoration: BoxDecoration(
                            color: Colors.white.withOpacity(.09),
                            borderRadius: BorderRadius.circular(40),
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                            children: colors.map((color) => GestureDetector(
                              onTap: () => setDialogState(() {
                                _selfieFlashColor = color;
                                setState(() {});
                              }),
                              child: AnimatedContainer(
                                duration: const Duration(milliseconds: 150),
                                width: 48, height: 48,
                                decoration: BoxDecoration(
                                  color: color,
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                    color: _selfieFlashColor == color
                                        ? const Color(0xFFFFFC00)
                                        : Colors.white54,
                                    width: _selfieFlashColor == color ? 3 : 1,
                                  ),
                                  boxShadow: _selfieFlashColor == color
                                      ? [const BoxShadow(color: Colors.white38, blurRadius: 8)]
                                      : null,
                                ),
                              ),
                            )).toList(),
                          ),
                        ),
                        const SizedBox(height: 16),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
                          decoration: BoxDecoration(
                            color: Colors.white.withOpacity(.07),
                            borderRadius: BorderRadius.circular(40),
                          ),
                          child: Row(
                            children: [
                              const Icon(Icons.brightness_low, color: Colors.white70, size: 20),
                              Expanded(
                                child: Slider(
                                  value: _selfieFlashLevel.toDouble(),
                                  min: 1, max: 4, divisions: 3,
                                  activeColor: const Color(0xFFFFFC00),
                                  inactiveColor: Colors.white24,
                                  onChanged: (value) => setDialogState(() {
                                    _selfieFlashLevel = value.round();
                                    setState(() {});
                                  }),
                                ),
                              ),
                              const Icon(Icons.brightness_high, color: Colors.white, size: 20),
                            ],
                          ),
                        ),
                        const SizedBox(height: 12),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(isArabic ? 'تفعيل فلاش السيلفي' : 'Enable selfie flash',
                              style: const TextStyle(color: Colors.white70, fontSize: 12)),
                            Switch(
                              value: _selfieFlashEnabled,
                              activeColor: const Color(0xFFFFFC00),
                              onChanged: (value) => setDialogState(() {
                                _selfieFlashEnabled = value;
                                setState(() {});
                              }),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
      transitionBuilder: (context, animation, secondaryAnimation, child) {
        final curved = CurvedAnimation(parent: animation, curve: Curves.easeOutCubic);
        return FadeTransition(
          opacity: curved,
          child: SlideTransition(
            position: Tween<Offset>(begin: const Offset(0, -0.08), end: Offset.zero).animate(curved),
            child: child,
          ),
        );
      },
    );
  }

  Widget _selfieFlashStyleChoice(String label, bool selected, VoidCallback onTap) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(label, style: TextStyle(
              color: selected ? const Color(0xFFFFFC00) : Colors.white60,
              fontSize: 16, fontWeight: FontWeight.w800,
            )),
            const SizedBox(height: 7),
            AnimatedContainer(
              duration: const Duration(milliseconds: 150),
              width: selected ? 52 : 0,
              height: 3,
              decoration: BoxDecoration(
                color: const Color(0xFFFFFC00),
                borderRadius: BorderRadius.circular(4),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showVideoQualityPicker() async {
    final isArabic = AppLocalizations.of(context).locale.languageCode == 'ar';
    const qualities = ['SD', 'HD', 'FHD'];
    const labels = ['480p', '720p', '1080p'];
    final selectedQuality = context.read<CameraProvider>().videoQuality;
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: const Color(0xFF202020),
      builder: (sheetContext) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: Text(isArabic ? 'جودة الفيديو' : 'Video quality',
              style: const TextStyle(color: Colors.white, fontSize: 18)),
          ),
          for (var i = 0; i < qualities.length; i++)
            ListTile(
              title: Text(labels[i], style: const TextStyle(color: Colors.white)),
              trailing: selectedQuality == qualities[i]
                ? const Icon(Icons.check, color: Color(0xFFFFFC00)) : null,
              onTap: () async {
                await context.read<CameraProvider>().setVideoQuality(qualities[i]);
                if (sheetContext.mounted) Navigator.pop(sheetContext);
              },
            ),
        ]),
      ),
    );
  }

  Widget _quickMenuItem({
    required IconData icon,
    required String label,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 5, vertical: 3),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: Colors.transparent,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, color: const Color(0xFFFFFC00), size: 21),
          const SizedBox(width: 12),
          Flexible(child: Text(label, style: const TextStyle(
            color: Colors.white, fontSize: 13, fontWeight: FontWeight.w700,
            shadows: [
              Shadow(color: Colors.black, blurRadius: 3, offset: Offset(0, 1)),
              Shadow(color: Colors.black87, blurRadius: 6),
            ],
          ))),
        ]),
      ),
    );
  }

  Future<void> _toggleVideoFromQuickAction(CameraProvider provider) async {
    if (provider.isRecording) {
      await _stopVideoRecordingAndSave();
    } else {
      await _startVideoRecording();
    }
  }

  Widget _buildQuickMenu(CameraProvider provider) {
    final isArabic = AppLocalizations.of(context).locale.languageCode == 'ar';
    final flashIcon = provider.flashMode == FlashMode.off ? Icons.flash_off
      : provider.flashMode == FlashMode.auto ? Icons.flash_auto
      : provider.flashMode == FlashMode.always ? Icons.flash_on : Icons.flashlight_on;
    return PositionedDirectional(
      start: 12,
      top: 8,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(mainAxisSize: MainAxisSize.min, children: [
            _smallTopAction(Icons.share_outlined, isArabic ? 'مشاركة' : 'Share', _openShare),
            const SizedBox(width: 6),
            _smallTopAction(Icons.language, isArabic ? 'اللغة' : 'Language', _showQuickLanguagePicker),
            const SizedBox(width: 6),
            _smallTopAction(Icons.timer_outlined, isArabic ? 'المؤقت' : 'Timer',
              () => _showQuickTimerPicker(provider)),
            const SizedBox(width: 6),
            _smallTopAction(provider.isRecording ? Icons.stop_circle : Icons.videocam,
              provider.isRecording
                ? (isArabic ? 'إيقاف الفيديو' : 'Stop video')
                : (isArabic ? 'بدء الفيديو' : 'Start video'),
              () => _toggleVideoFromQuickAction(provider)),
          ]),
          const SizedBox(height: 5),
          Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            InkWell(
              customBorder: const CircleBorder(),
              onTap: _quickMenuOpen ? _closeQuickMenu : _openQuickMenu,
              child: SizedBox(
                width: 58, height: 58,
                child: Image.asset('assets/images/settings_cat.webp',
                  fit: BoxFit.contain,
                  errorBuilder: (_, __, ___) => const Icon(Icons.pets, color: Color(0xFFFFFC00), size: 38)),
              ),
            ),
            if (!_quickMenuOpen)
              Padding(
                padding: const EdgeInsets.only(top: 1, left: 3),
                child: Text(isArabic ? 'الخيارات' : 'Options', style: const TextStyle(
                  color: Colors.white, fontSize: 12, fontWeight: FontWeight.w700,
                  shadows: [Shadow(color: Colors.black, blurRadius: 2)],
                )),
              ),
            ClipRect(
              child: AnimatedSize(
                duration: const Duration(milliseconds: 360),
                curve: Curves.easeOutCubic,
                alignment: Alignment.topCenter,
                child: AnimatedSlide(
                  duration: const Duration(milliseconds: 360),
                  curve: Curves.easeOutCubic,
                  offset: _quickMenuOpen ? Offset.zero : const Offset(0, -0.12),
                  child: SizedBox(
                    width: _quickMenuOpen ? 226 : 0,
                    height: _quickMenuOpen ? 430 : 0,
                    child: _quickMenuOpen
                      ? SingleChildScrollView(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              _quickMenuItem(icon: flashIcon, label: isArabic ? 'الفلاش' : 'Flash', onTap: () { _closeQuickMenu(); provider.toggleFlash(); }),
                              _quickMenuItem(icon: Icons.flashlight_on, label: isArabic ? 'فلاش السيلفي' : 'Selfie flash', onTap: () { _closeQuickMenu(); _showSelfieFlashPicker(); }),
                              _quickMenuItem(icon: Icons.high_quality, label: isArabic ? 'جودة الفيديو' : 'Video quality', onTap: () { _closeQuickMenu(); _showVideoQualityPicker(); }),
                              _quickMenuItem(icon: Icons.tune, label: isArabic ? 'الفلاتر' : 'Filters', onTap: () { _closeQuickMenu(); _showToolSheet('filters'); }),
                              _quickMenuItem(icon: Icons.auto_awesome, label: isArabic ? 'المؤثرات' : 'Effects', onTap: () { _closeQuickMenu(); _showToolSheet('effects'); }),
                              _quickMenuItem(icon: Icons.crop_original, label: isArabic ? 'القوالب' : 'Templates', onTap: () { _closeQuickMenu(); _showToolSheet('templates'); }),
                              _quickMenuItem(icon: Icons.emoji_emotions_outlined, label: isArabic ? 'الملصقات' : 'Stickers', onTap: () { _closeQuickMenu(); _showToolSheet('stickers'); }),
                              _quickMenuItem(icon: Icons.face_retouching_natural, label: isArabic ? 'تجميل الوجه' : 'Face beauty', onTap: () { _closeQuickMenu(); _showBeautySheet(); }),
                              _quickMenuItem(icon: provider.gridEnabled ? Icons.grid_on : Icons.grid_off, label: isArabic ? 'الشبكة' : 'Grid', onTap: () { _closeQuickMenu(); provider.toggleGrid(); }),
                              _quickMenuItem(icon: Icons.timer_outlined, label: isArabic ? 'المؤقت' : 'Timer', onTap: () { _closeQuickMenu(); _showQuickTimerPicker(provider); }),
                              _quickMenuItem(icon: Icons.music_note, label: isArabic ? 'الموسيقى' : 'Music', onTap: () { _closeQuickMenu(); _showMusicSheet(); }),
                              _quickMenuItem(icon: Icons.language, label: isArabic ? 'اللغات' : 'Languages', onTap: () { _closeQuickMenu(); _showQuickLanguagePicker(); }),
                              _quickMenuItem(icon: provider.audioEnabled ? Icons.mic : Icons.mic_off,
                                label: isArabic ? 'صوت الفيديو' : 'Video audio',
                                onTap: () { _closeQuickMenu(); _toggleRecordingAudio(); }),

                            ],
                          ),
                        )
                      : const SizedBox.shrink(),
                  ),
                ),
              ),
            ),
          ]),
        ],
      ),
    );
  }

  Widget _smallTopAction(IconData icon, String tooltip, VoidCallback onTap) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: Colors.black.withOpacity(.28),
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: SizedBox(width: 42, height: 42,
            child: Icon(icon, color: Colors.white, size: 21)),
        ),
      ),
    );
  }

  Widget _buildTrackedStickerOverlay() {
    final tracked = _trackedFace;
    if (tracked == null) return const SizedBox.shrink();
    final face = tracked['face'] as Map<String, dynamic>;
    final frameWidth = (tracked['imageWidth'] as num).toDouble();
    final frameHeight = (tracked['imageHeight'] as num).toDouble();
    if (frameWidth <= 0 || frameHeight <= 0) return const SizedBox.shrink();

    return Positioned.fill(
      child: IgnorePointer(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final viewWidth = constraints.maxWidth;
            final viewHeight = constraints.maxHeight;
            // Match PreviewView's FILL_CENTER crop so the sticker follows the displayed face.
            final scaleX = viewWidth / frameWidth;
            final scaleY = viewHeight / frameHeight;
            final scale = scaleX > scaleY ? scaleX : scaleY;
            final cropX = (viewWidth - frameWidth * scale) / 2;
            final cropY = (viewHeight - frameHeight * scale) / 2;
            final left = (face['left'] as num).toDouble();
            final right = (face['right'] as num).toDouble();
            final faceTop = (face['top'] as num).toDouble() * scale + cropY;
            var centerX = ((left + right) / 2) * scale + cropX;
            final faceWidth = (right - left) * scale;
            final isFront = context.read<CameraProvider>().currentDirection == CameraLensDirection.front;
            if (isFront) centerX = viewWidth - centerX;
            final stickerSize = (faceWidth * .58).clamp(54.0, 112.0).toDouble();
            final roll = ((face['roll'] as num?)?.toDouble() ?? 0) * 0.01745329252;
            final yaw = ((face['yaw'] as num?)?.toDouble() ?? 0).clamp(-35.0, 35.0).toDouble();
            final centerOffset = yaw * .45;
            return Stack(
              clipBehavior: Clip.none,
              children: [
                Positioned(
                  left: centerX - stickerSize / 2 + centerOffset,
                  top: faceTop - stickerSize * .58,
                  width: stickerSize,
                  height: stickerSize,
                  child: Center(
                    child: Transform.rotate(
                      angle: roll,
                      child: Text(
                        _selectedSticker!,
                        style: TextStyle(
                          fontSize: stickerSize * .82,
                          height: 1,
                          shadows: const [Shadow(color: Colors.black54, blurRadius: 10)],
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<CameraProvider>();
    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (Platform.isAndroid)
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapDown: _onTapToFocus,
                child: AndroidView(
                  key: _cameraPreviewKey,
                  viewType: 'snapshot_pro/camera_preview',
                  onPlatformViewCreated: _onNativeCameraViewCreated,
                  creationParamsCodec: const StandardMessageCodec(),
                ),
              )
            else if (provider.isCameraInitialized && provider.cameraController != null)
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapDown: _onTapToFocus,
                child: ColorFiltered(
                  key: _cameraPreviewKey,
                  colorFilter: _previewEffectColor(_selectedEffect),
                  child: ColorFiltered(
                    colorFilter: _filterColor(provider.currentFilter),
                    child: CameraPreview(provider.cameraController!),
                  ),
                ),
              )
            else if (provider.cameraError != null)
              _CameraStartupError(
                message: provider.cameraError!,
                onRetry: () => _initializeCamera(force: true),
              )
            else
              const Center(
                child: CircularProgressIndicator(color: Color(0xFFFFFC00)),
              ),

            if (Platform.isAndroid && provider.cameraError != null)
              Positioned.fill(
                child: _CameraStartupError(
                  message: provider.cameraError!,
                  onRetry: () => _initializeCamera(force: true),
                ),
              ),

            if (_selectedEffect == 'vignette')
              Positioned.fill(
                child: IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: RadialGradient(
                        center: Alignment.center,
                        radius: 0.82,
                        colors: [Colors.transparent, Colors.black.withOpacity(.52)],
                        stops: const [0.48, 1.0],
                      ),
                    ),
                  ),
                ),
              ),
            if (_selectedEffect == 'glow')
              Positioned.fill(
                child: IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: RadialGradient(
                        center: Alignment.center,
                        radius: 0.9,
                        colors: [Colors.white.withOpacity(.13), Colors.transparent],
                        stops: const [0.0, 1.0],
                      ),
                    ),
                  ),
                ),
              ),
            if (_selectedEffect == 'grain')
              const Positioned.fill(
                child: IgnorePointer(child: CustomPaint(painter: _LiveGrainPainter())),
              ),
            if (_selectedEffect == 'sunlight')
              Positioned.fill(child: IgnorePointer(child: DecoratedBox(
                decoration: BoxDecoration(gradient: LinearGradient(
                  begin: Alignment.topLeft, end: Alignment.bottomRight,
                  colors: [const Color(0xFFFFD18A).withOpacity(.25), Colors.transparent, Colors.transparent],
                  stops: const [0, .48, 1],
                )),
              ))),
            if (_selectedEffect == 'dreamy')
              Positioned.fill(child: IgnorePointer(child: DecoratedBox(
                decoration: BoxDecoration(color: Colors.white.withOpacity(.10)),
              ))),
            if (_showFocusIndicator && _focusPoint != null)
              Positioned(
                left: _focusPoint!.dx - 40,
                top: _focusPoint!.dy - 40,
                child: IgnorePointer(
                  child: Container(
                    width: 80,
                    height: 80,
                    decoration: BoxDecoration(
                      border: Border.all(color: Colors.yellow, width: 2),
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                ),
              ),


            if (_selectedTemplate != null && !_isTimestampTemplate(_selectedTemplate))
              Positioned.fill(
                child: IgnorePointer(
                  child: CustomPaint(
                    painter: _TemplateOverlayPainter(_selectedTemplate!),
                  ),
                ),
              ),
            if (_isTimestampTemplate(_selectedTemplate))
              Positioned(
                left: 18, right: 18, bottom: 118,
                child: IgnorePointer(child: Center(child: _buildTimestampPreview())),
              ),
            if (_composingVideo)
              Positioned.fill(
                child: Container(
                  color: Colors.black.withOpacity(.72),
                  child: Center(child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const CircularProgressIndicator(color: Color(0xFFFFFC00)),
                      const SizedBox(height: 14),
                      Text(AppLocalizations.of(context).locale.languageCode == 'ar'
                        ? 'جارٍ دمج الموسيقى والصوت وتجهيز الفيديو...'
                        : 'Mixing audio and preparing video...',
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600)),
                    ],
                  )),
                ),
              ),
            if (Platform.isAndroid && _selectedSticker != null && _selectedSticker != 'none')
              _buildTrackedStickerOverlay(),

            if (provider.gridEnabled)
              const Positioned.fill(
                child: IgnorePointer(child: CustomPaint(painter: _CameraGridPainter())),
              ),

            // The flash animation must never intercept camera controls.
            IgnorePointer(
              child: AnimatedBuilder(
                animation: _flashAnimation,
                builder: (context, child) {
                  final opacity = (1 - (_flashAnimation.value * 2 - 1).abs())
                      .clamp(0.0, 1.0);
                  return Opacity(
                    opacity: opacity,
                    child: const ColoredBox(color: Colors.white),
                  );
                },
              ),
            ),

            if (_processingPhoto)
              Positioned.fill(
                child: IgnorePointer(
                  child: ColoredBox(
                    color: Color(0x66000000),
                    child: Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const SizedBox(
                            width: 42,
                            height: 42,
                            child: CircularProgressIndicator(
                              strokeWidth: 3,
                              color: Color(0xFFFFFC00),
                            ),
                          ),
                          const SizedBox(height: 14),
                          Text(
                            AppLocalizations.of(context).locale.languageCode == 'ar'
                                ? 'جارٍ معالجة الصورة...'
                                : 'Processing photo...',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),

            if (_selfieFlashEnabled && provider.currentDirection == CameraLensDirection.front)
              Positioned.fill(
                child: IgnorePointer(
                  child: CustomPaint(painter: _SelfieEdgeFlashPainter(_selfieFlashLevel, _selfieFlashColor, _selfieFlashStyle)),
                ),
              ),

            if (_countdownValue != null)
              Positioned.fill(
                child: IgnorePointer(
                  child: Center(
                    child: Container(
                      width: 142, height: 142,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: Colors.black.withOpacity(.48),
                        shape: BoxShape.circle,
                        border: Border.all(color: const Color(0xFFFFFC00), width: 3),
                      ),
                      child: Text('$_countdownValue',
                        style: const TextStyle(
                          color: Color(0xFFFFFC00), fontSize: 82,
                          fontWeight: FontWeight.w800, height: 1,
                          shadows: [Shadow(color: Colors.black87, blurRadius: 12)])),
                    ),
                  ),
                ),
              ),

            _buildQuickMenu(provider),

            Positioned(
              bottom: 0,
              left: 0,
              right: 0,
              child: BottomControlBar(
                 onCaptureDown: _onCapturePressDown,
                 onCaptureUp: _onCapturePressUp,
                 onCaptureCancel: _onCapturePressCancel,
                onToggleCamera: () => provider.toggleCamera(),
                isRecording: provider.isRecording,
                recordingSeconds: _recordingSeconds,
                recordingBlink: _recordingBlinkVisible,

                onOpenBeauty: _showBeautySheet,
                onOpenGallery: _openGallery,
                onOpenFilters: () => _showToolSheet('filters'),
                onOpenTemplates: () => _showToolSheet('templates'),
                onOpenStickers: () => _showToolSheet('stickers'),
                onOpenEffects: () => _showToolSheet('effects'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _IntensityCurvePainter extends CustomPainter {
  final double value;
  const _IntensityCurvePainter(this.value);

  @override
  void paint(Canvas canvas, Size size) {
    final grid = Paint()..color = Colors.white.withOpacity(.12)..strokeWidth = 1;
    for (var i = 1; i < 4; i++) {
      final y = size.height * i / 4;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), grid);
    }
    final path = Path()..moveTo(0, size.height * .82);
    path.cubicTo(size.width * .22, size.height * .82,
      size.width * .30, size.height * .18,
      size.width * value, size.height * (1 - value * .82));
    final glow = Paint()..color = const Color(0xFFFFFC00).withOpacity(.18)
      ..style = PaintingStyle.stroke..strokeWidth = 8..strokeCap = StrokeCap.round
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5);
    canvas.drawPath(path, glow);
    final line = Paint()..color = const Color(0xFFFFFC00)
      ..style = PaintingStyle.stroke..strokeWidth = 2.5..strokeCap = StrokeCap.round;
    canvas.drawPath(path, line);
    final point = Offset(size.width * value, size.height * (1 - value * .82));
    canvas.drawCircle(point, 5, Paint()..color = const Color(0xFFFFFC00));
    canvas.drawCircle(point, 8, Paint()..color = const Color(0xFFFFFC00).withOpacity(.25));
  }

  @override
  bool shouldRepaint(covariant _IntensityCurvePainter oldDelegate) => oldDelegate.value != value;
}

class _SelfieEdgeFlashPainter extends CustomPainter {
  final int level;
  final Color color;
  final String style;

  const _SelfieEdgeFlashPainter(this.level, this.color, this.style);

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final strength = level.clamp(1, 4).toDouble();
    // A screen flash should illuminate the live selfie preview, not draw a
    // decorative outline. Build wide, feathered light fields from all edges.
    final band = (size.shortestSide * (style == 'circular' ? .40 : .34))
        .clamp(112.0, 280.0).toDouble();
    final peak = (.34 + strength * .145).clamp(.0, .94).toDouble();
    final rect = Offset.zero & size;

    void edge(Rect area, Alignment begin, Alignment end, List<double> stops) {
      final paint = Paint()
        ..shader = LinearGradient(
          begin: begin,
          end: end,
          colors: [
            color.withOpacity(peak),
            color.withOpacity(peak * .62),
            color.withOpacity(peak * .16),
            color.withOpacity(0),
          ],
          stops: stops,
        ).createShader(area);
      canvas.drawRect(area, paint);
    }

    // Top and bottom glow. Circular mode uses a wider, softer falloff.
    edge(Rect.fromLTWH(0, 0, size.width, band),
        Alignment.topCenter, Alignment.bottomCenter,
        style == 'circular' ? const [0, .30, .72, 1] : const [0, .20, .58, 1]);
    edge(Rect.fromLTWH(0, size.height - band, size.width, band),
        Alignment.bottomCenter, Alignment.topCenter,
        style == 'circular' ? const [0, .22, .62, 1] : const [0, .14, .48, 1]);

    // Side illumination extends the glow inward, like a front-screen flash.
    edge(Rect.fromLTWH(0, 0, band, size.height),
        Alignment.centerLeft, Alignment.centerRight,
        style == 'circular' ? const [0, .26, .68, 1] : const [0, .18, .54, 1]);
    edge(Rect.fromLTWH(size.width - band, 0, band, size.height),
        Alignment.centerRight, Alignment.centerLeft,
        style == 'circular' ? const [0, .18, .58, 1] : const [0, .12, .42, 1]);

    // Soft corner pools remove the hard rectangular-frame appearance.
    final cornerRadius = band * (style == 'circular' ? .92 : .68);
    for (final center in <Offset>[
      Offset.zero,
      Offset(size.width, 0),
      Offset(0, size.height),
      Offset(size.width, size.height),
    ]) {
      final cornerPaint = Paint()
        ..shader = RadialGradient(
          colors: [color.withOpacity(peak * .72), color.withOpacity(0)],
        ).createShader(Rect.fromCircle(center: center, radius: cornerRadius));
      canvas.drawCircle(center, cornerRadius, cornerPaint);
    }
    // A very light global lift keeps the centre from looking like a dark hole.
    final lift = Paint()
      ..shader = RadialGradient(
        center: Alignment.center,
        radius: 1.05,
        colors: [color.withOpacity(.035 * strength), color.withOpacity(.12 * strength)],
        stops: const [0, 1],
      ).createShader(rect);
    canvas.drawRect(rect, lift);
  }

  @override
  bool shouldRepaint(covariant _SelfieEdgeFlashPainter oldDelegate) =>
      oldDelegate.level != level ||
      oldDelegate.color != color ||
      oldDelegate.style != style;
}

class _TemplateOverlayPainter extends CustomPainter {
  final String templateId;
  const _TemplateOverlayPainter(this.templateId);

  @override
  void paint(Canvas canvas, Size size) {
    final gold = Paint()
      ..color = const Color(0xFFFFD700)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3;
    final subtle = Paint()
      ..color = Colors.white.withOpacity(.48)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;
    final rect = Offset.zero & size;
    if (templateId == 'gold') {
      canvas.drawRRect(RRect.fromRectAndRadius(rect.deflate(10), const Radius.circular(8)), gold);
      canvas.drawRRect(RRect.fromRectAndRadius(rect.deflate(17), const Radius.circular(5)), subtle);
    } else if (templateId == 'film') {
      final band = Paint()..color = Colors.black.withOpacity(.56);
      canvas.drawRect(Rect.fromLTWH(0, 0, size.width, 25), band);
      canvas.drawRect(Rect.fromLTWH(0, size.height - 25, size.width, 25), band);
      final hole = Paint()..color = const Color(0xFFFFFC00);
      for (double x = 12; x < size.width - 8; x += 24) {
        canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(x, 8, 11, 8), const Radius.circular(2)), hole);
        canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(x, size.height - 16, 11, 8), const Radius.circular(2)), hole);
      }
    } else if (templateId == 'polaroid') {
      final frame = Paint()..color = const Color(0xFFF8F5EA)..style = PaintingStyle.stroke..strokeWidth = 3;
      canvas.drawRect(rect.deflate(8), frame);
      canvas.drawRect(Rect.fromLTWH(10, size.height - 82, size.width - 20, 72),
        Paint()..color = const Color(0xFFF8F5EA).withOpacity(.92));
    } else if (templateId == 'neon') {
      final cyan = Paint()..color = const Color(0xFF40EBFF)..style = PaintingStyle.stroke..strokeWidth = 3;
      final pink = Paint()..color = const Color(0xFFFF37BE)..style = PaintingStyle.stroke..strokeWidth = 1.5;
      canvas.drawRRect(RRect.fromRectAndRadius(rect.deflate(8), const Radius.circular(16)), cyan);
      canvas.drawRRect(RRect.fromRectAndRadius(rect.deflate(15), const Radius.circular(12)), pink);
    } else if (templateId == 'corner_gold' || templateId == 'white_frame') {
      final paint = Paint()
        ..color = templateId == 'corner_gold' ? const Color(0xFFE8BE56) : Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = templateId == 'corner_gold' ? 3 : 2;
      const length = 38.0;
      for (final x in [14.0, size.width - 14]) {
        for (final y in [14.0, size.height - 14]) {
          final sx = x < size.width / 2 ? 1.0 : -1.0;
          final sy = y < size.height / 2 ? 1.0 : -1.0;
          canvas.drawLine(Offset(x, y), Offset(x + sx * length, y), paint);
          canvas.drawLine(Offset(x, y), Offset(x, y + sy * length), paint);
        }
      }
      if (templateId == 'white_frame') canvas.drawRect(rect.deflate(9), paint);
    } else if (templateId == 'minimal') {
      final frame = Paint()..color = Colors.white.withOpacity(.82)..style = PaintingStyle.stroke..strokeWidth = 2;
      canvas.drawRect(rect.deflate(12), frame);
    } else if (templateId == 'instant') {
      final fill = Paint()..color = Colors.white.withOpacity(.10);
      canvas.drawRect(Rect.fromLTWH(10, size.height - 76, size.width - 20, 66), fill);
      canvas.drawRect(rect.deflate(10), subtle);
    } else {
      // Classic uses discreet corner marks instead of a bright white box.
      const length = 34.0;
      for (final x in [12.0, size.width - 12]) {
        for (final y in [12.0, size.height - 12]) {
          final sx = x < size.width / 2 ? 1.0 : -1.0;
          final sy = y < size.height / 2 ? 1.0 : -1.0;
          canvas.drawLine(Offset(x, y), Offset(x + sx * length, y), subtle);
          canvas.drawLine(Offset(x, y), Offset(x, y + sy * length), subtle);
        }
      }
    }
  }

  @override
  bool shouldRepaint(covariant _TemplateOverlayPainter oldDelegate) =>
      oldDelegate.templateId != templateId;
}

class _CameraStartupError extends StatelessWidget {
  final String message;
  final VoidCallback onRetry;

  const _CameraStartupError({
    required this.message,
    required this.onRetry,
  });

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.camera_alt_outlined, color: Colors.white70, size: 56),
            const SizedBox(height: 18),
            const Text(
              'تعذر تشغيل الكاميرا',
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 10),
            Text(
              message,
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.white70, height: 1.5),
            ),
            const SizedBox(height: 20),
            FilledButton.icon(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh),
              label: const Text('إعادة المحاولة'),
            ),
          ],
        ),
      ),
    );
  }
}

class PhotoPreviewScreen extends StatefulWidget {
  final String imagePath;

  const PhotoPreviewScreen({super.key, required this.imagePath});

  @override
  State<PhotoPreviewScreen> createState() => _PhotoPreviewScreenState();
}

class _PhotoPreviewScreenState extends State<PhotoPreviewScreen> {
  static const MethodChannel _mediaChannel = MethodChannel('snapshot_pro/media');
  bool _saving = false;

  Future<void> _saveToGallery() async {
    if (_saving) return;
    setState(() => _saving = true);
    final isArabic = AppLocalizations.of(context).locale.languageCode == 'ar';
    try {
      final sdk = await _mediaChannel.invokeMethod<int>('getSdkInt') ?? 0;
      if (sdk > 0 && sdk < 29) {
        final permission = await Permission.storage.request();
        if (!permission.isGranted) {
          throw PlatformException(
            code: 'STORAGE_PERMISSION_DENIED',
            message: isArabic
                ? 'يجب السماح بالوصول إلى مساحة التخزين لحفظ الصورة.'
                : 'Storage permission is required to save this photo.',
          );
        }
      }
      await _mediaChannel.invokeMethod<String>(
        'saveImage', <String, Object>{'path': widget.imagePath},
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(isArabic ? 'تم حفظ الصورة في معرض الصور' : 'Photo saved to Gallery'),
      ));
      Navigator.pop(context);
    } on PlatformException catch (error) {
      if (!mounted) return;
      final detail = error.message;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text((isArabic ? 'فشل حفظ الصورة' : 'Could not save photo') +
            (detail == null ? '' : ': $detail')),
      ));
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text((isArabic ? 'فشل حفظ الصورة: ' : 'Could not save photo: ') + error.toString()),
      ));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final isArabic = l10n.locale.languageCode == 'ar';
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        children: [
          Center(child: Image.file(File(widget.imagePath), fit: BoxFit.contain)),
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
                  onTap: _saving ? () {} : () => Navigator.pop(context),
                ),
                _ActionButton(
                  icon: _saving ? Icons.hourglass_top : Icons.save_alt,
                  label: _saving
                      ? (isArabic ? 'جارٍ الحفظ...' : 'Saving...')
                      : (isArabic ? 'حفظ في المعرض' : 'Save to Gallery'),
                  color: Colors.green,
                  onTap: _saveToGallery,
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

class _CameraGridPainter extends CustomPainter {
  const _CameraGridPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = Colors.white.withOpacity(0.55)
      ..strokeWidth = 0.7
      ..style = PaintingStyle.stroke;
    for (var i = 1; i < 3; i++) {
      final x = size.width * i / 3;
      final y = size.height * i / 3;
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), paint);
      canvas.drawLine(Offset(0, y), Offset(size.width, y), paint);
    }
  }

  @override
  bool shouldRepaint(covariant _CameraGridPainter oldDelegate) => false;
}


ColorFilter _scaledColorMatrix(List<double> matrix, double strength) {
  const identity = <double>[
    1,0,0,0,0, 0,1,0,0,0, 0,0,1,0,0, 0,0,0,1,0,
  ];
  final amount = strength.clamp(0.0, 1.0);
  return ColorFilter.matrix(List<double>.generate(
    20, (index) => identity[index] + (matrix[index] - identity[index]) * amount,
    growable: false,
  ));
}

ColorFilter _previewEffectColor(String? id, [double strength = 1.0]) {
  switch (id) {
    case 'fade':
      return _scaledColorMatrix(<double>[
        .90, 0, 0, 0, 22,
        0, .90, 0, 0, 22,
        0, 0, .90, 0, 22,
        0, 0, 0, 1, 0,
      ], strength);
    case 'matte':
      return _scaledColorMatrix(<double>[
        .88, 0, 0, 0, 28,
        0, .88, 0, 0, 28,
        0, 0, .88, 0, 28,
        0, 0, 0, 1, 0,
      ], strength);
    case 'sunlight':
      return _scaledColorMatrix(<double>[
        1.08, .02, 0, 0, 18,
        .02, 1.02, 0, 0, 10,
        0, 0, .88, 0, -2,
        0, 0, 0, 1, 0,
      ], strength);
    case 'dreamy':
      return _scaledColorMatrix(<double>[
        .94, 0, 0, 0, 22,
        0, .94, 0, 0, 22,
        0, 0, .94, 0, 22,
        0, 0, 0, 1, 0,
      ], strength);
    case 'noir':
      return _scaledColorMatrix(<double>[
        .255, .715, .072, 0, -18,
        .255, .715, .072, 0, -18,
        .255, .715, .072, 0, -18,
        0, 0, 0, 1, 0,
      ], strength);
    case 'bloom':
      return _scaledColorMatrix(<double>[
        1.08, 0, 0, 0, 12,
        0, 1.06, 0, 0, 12,
        0, 0, 1.04, 0, 12,
        0, 0, 0, 1, 0,
      ], strength);
    case 'light_leak':
      return _scaledColorMatrix(<double>[
        1.10, .02, .02, 0, 28,
        .02, 1.02, .02, 0, 14,
        .02, .02, .92, 0, 0,
        0, 0, 0, 1, 0,
      ], strength);
    case 'frost':
      return _scaledColorMatrix(<double>[
        .90, .03, .10, 0, 18,
        .02, 1.02, .04, 0, 18,
        .08, .10, 1.18, 0, 30,
        0, 0, 0, 1, 0,
      ], strength);
    default:
      return const ColorFilter.mode(Colors.transparent, BlendMode.dst);
  }
}

class _LiveGrainPainter extends CustomPainter {
  const _LiveGrainPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..strokeWidth = 1.1;
    // A fixed lightweight pattern avoids per-frame random allocations.
    for (var y = 8; y < size.height; y += 17) {
      for (var x = 7; x < size.width; x += 19) {
        final selector = ((x * 31 + y * 17) % 7);
        paint.color = Colors.white.withOpacity(selector < 2 ? .18 : .07);
        canvas.drawCircle(Offset(x.toDouble(), y.toDouble()), 0.65, paint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _LiveGrainPainter oldDelegate) => false;
}

ColorFilter _filterColor(String id, [double strength = 1.0]) {
  switch (id) {
    case 'bw':
      return _scaledColorMatrix(<double>[
        0.213, 0.715, 0.072, 0, 0,
        0.213, 0.715, 0.072, 0, 0,
        0.213, 0.715, 0.072, 0, 0,
        0, 0, 0, 1, 0,
      ], strength);
    case 'warm':
    case 'vintage':
    case 'retro':
      return _scaledColorMatrix(<double>[
        1.12, 0.02, 0, 0, 8,
        0, 1.02, 0, 0, 2,
        0, 0, 0.82, 0, -4,
        0, 0, 0, 1, 0,
      ], strength);
    case 'cool':
      return _scaledColorMatrix(<double>[
        0.94, 0, 0, 0, 0,
        0, 1.02, 0, 0, 0,
        0, 0, 1.14, 0, 8,
        0, 0, 0, 1, 0,
      ], strength);
    case 'vivid':
    case 'ins_style':
      return _scaledColorMatrix(<double>[
        1.22, -0.08, -0.08, 0, 0,
        -0.08, 1.22, -0.08, 0, 0,
        -0.08, -0.08, 1.22, 0, 0,
        0, 0, 0, 1, 0,
      ], strength);
    case 'soft':
      return _scaledColorMatrix(<double>[
        1.06, 0, 0, 0, 8,
        0, 1.06, 0, 0, 8,
        0, 0, 1.06, 0, 8,
        0, 0, 0, 1, 0,
      ], strength);
    case 'dramatic':
      return _scaledColorMatrix(<double>[
        1.28, 0, 0, 0, -18,
        0, 1.28, 0, 0, -18,
        0, 0, 1.28, 0, -18,
        0, 0, 0, 1, 0,
      ], strength);
    case 'sepia':
      return _scaledColorMatrix(<double>[
        .393, .769, .189, 0, 0,
        .349, .686, .168, 0, 0,
        .272, .534, .131, 0, 0,
        0, 0, 0, 1, 0,
      ], strength);
    case 'rose':
      return _scaledColorMatrix(<double>[
        1.10, .02, .04, 0, 5,
        .02, .96, .02, 0, 0,
        .04, .01, 1.08, 0, 4,
        0, 0, 0, 1, 0,
      ], strength);
    case 'teal':
      return _scaledColorMatrix(<double>[
        .92, .02, .02, 0, 0,
        .02, 1.04, .02, 0, 2,
        .02, .08, 1.12, 0, 8,
        0, 0, 0, 1, 0,
      ], strength);
    case 'pastel':
      return _scaledColorMatrix(<double>[
        .92, .03, .03, 0, 18,
        .03, .92, .03, 0, 18,
        .03, .03, .92, 0, 18,
        0, 0, 0, 1, 0,
      ], strength);
    case 'cinematic':
      return _scaledColorMatrix(<double>[
        1.12, .02, -.04, 0, -8,
        -.02, 1.04, .02, 0, 1,
        .02, .06, .92, 0, 3,
        0, 0, 0, 1, 0,
      ], strength);
    case 'sunset':
      return _scaledColorMatrix(<double>[
        1.18, .03, 0, 0, 10,
        .02, 1.02, 0, 0, 2,
        0, 0, .82, 0, -8,
        0, 0, 0, 1, 0,
      ], strength);
    case 'emerald':
      return _scaledColorMatrix(<double>[
        .94, .04, .02, 0, 0,
        .02, 1.12, .04, 0, 4,
        .04, .08, .92, 0, 0,
        0, 0, 0, 1, 0,
      ], strength);
    case 'lavender':
      return _scaledColorMatrix(<double>[
        1.02, .02, .08, 0, 4,
        .02, .94, .06, 0, 0,
        .06, .02, 1.14, 0, 8,
        0, 0, 0, 1, 0,
      ], strength);
    case 'midnight':
      return _scaledColorMatrix(<double>[
        .78, .02, .08, 0, -12,
        .02, .84, .12, 0, -8,
        .08, .12, 1.18, 0, 8,
        0, 0, 0, 1, 0,
      ], strength);
    case 'natural':
    case 'original':
    default:
      return const ColorFilter.mode(Colors.transparent, BlendMode.dst);
  }
}
