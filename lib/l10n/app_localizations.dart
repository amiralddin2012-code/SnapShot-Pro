import 'package:flutter/material.dart';

class AppLocalizations {
  final Locale locale;
  
  AppLocalizations(this.locale);
  
  static AppLocalizations of(BuildContext context) {
    return Localizations.of<AppLocalizations>(context, AppLocalizations)!;
  }
  
  static const LocalizationsDelegate<AppLocalizations> delegate = 
      _AppLocalizationsDelegate();
  
  // قاموس الترجمات الكامل
  static const Map<String, Map<String, String>> _translations = {
    'ar': {
      'app_name': 'SnapShot Pro',
      'photo': 'صورة',
      'video': 'فيديو',
      'filters': 'فلاتر',
      'stickers': 'ملصقات',
      'beauty': 'تجميل',
      'reshape': 'تعديل الشكل',
      'makeup': 'مكياج',
      'templates': 'قوالب',
      'flash': 'فلاش',
      'flash_off': 'إيقاف الفلاش',
      'flash_on': 'تشغيل الفلاش',
      'flash_auto': 'فلاش تلقائي',
      'timer': 'مؤقت',
      'grid': 'شبكة',
      'settings': 'الإعدادات',
      'save': 'حفظ',
      'share': 'مشاركة',
      'retake': 'إعادة',
      'use_photo': 'استخدام الصورة',
      'no_face_detected': 'لم يتم اكتشاف أي وجه',
      'check_lighting': 'يرجى تحسين الإضاءة',
      'tap_to_focus': 'اضغط للتركيز',
      'swipe_for_filters': 'اسحب للفلاتر',
      'hold_to_record': 'اضغط مطولاً للتسجيل',
      'beauty_level': 'مستوى التجميل',
      'skin_smooth': 'تنعيم البشرة',
      'skin_whiten': 'تفتيح البشرة',
      'eye_enlarge': 'تكبير العيون',
      'face_slim': 'تسمير الوجه',
      'nose_slim': 'تصغير الأنف',
      'lips_enhance': 'تعزيز الشفاه',
      'gallery': 'المعرض',
      'switch_camera': 'تبديل الكاميرا',
    },
    'en': {
      'app_name': 'SnapShot Pro',
      'photo': 'Photo',
      'video': 'Video',
      'filters': 'Filters',
      'stickers': 'Stickers',
      'beauty': 'Beauty',
      'reshape': 'Reshape',
      'makeup': 'Makeup',
      'templates': 'Templates',
      'flash': 'Flash',
      'flash_off': 'Flash Off',
      'flash_on': 'Flash On',
      'flash_auto': 'Auto Flash',
      'timer': 'Timer',
      'grid': 'Grid',
      'settings': 'Settings',
      'save': 'Save',
      'share': 'Share',
      'retake': 'Retake',
      'use_photo': 'Use Photo',
      'no_face_detected': 'No face detected',
      'check_lighting': 'Please improve lighting',
      'tap_to_focus': 'Tap to focus',
      'swipe_for_filters': 'Swipe for filters',
      'hold_to_record': 'Hold to record',
      'beauty_level': 'Beauty Level',
      'skin_smooth': 'Skin Smooth',
      'skin_whiten': 'Skin Whiten',
      'eye_enlarge': 'Eye Enlarge',
      'face_slim': 'Face Slim',
      'nose_slim': 'Nose Slim',
      'lips_enhance': 'Lips Enhance',
      'gallery': 'Gallery',
      'switch_camera': 'Switch camera',
    },
    'fr': {
      'app_name': 'SnapShot Pro',
      'photo': 'Photo',
      'video': 'Vidéo',
      'filters': 'Filtres',
      'stickers': 'Autocollants',
      'beauty': 'Beauté',
      'reshape': 'Remodeler',
      'makeup': 'Maquillage',
      'templates': 'Modèles',
      'flash': 'Flash',
      'flash_off': 'Flash éteint',
      'flash_on': 'Flash allumé',
      'flash_auto': 'Flash auto',
      'timer': 'Minuteur',
      'grid': 'Grille',
      'settings': 'Paramètres',
      'save': 'Enregistrer',
      'share': 'Partager',
      'retake': 'Reprendre',
      'use_photo': 'Utiliser',
      'no_face_detected': 'Aucun visage détecté',
      'check_lighting': 'Améliorez l\'éclairage',
      'tap_to_focus': 'Appuyez pour focaliser',
      'swipe_for_filters': 'Glissez pour les filtres',
      'hold_to_record': 'Maintenez pour enregistrer',
      'beauty_level': 'Niveau de beauté',
      'skin_smooth': 'Lisser la peau',
      'skin_whiten': 'Éclaircir la peau',
      'eye_enlarge': 'Agrandir les yeux',
      'face_slim': 'Affiner le visage',
      'nose_slim': 'Affiner le nez',
      'lips_enhance': 'Améliorer les lèvres',
      'gallery': 'Galerie',
      'switch_camera': 'Changer de caméra',
    },
    'de': {
      'app_name': 'SnapShot Pro',
      'photo': 'Foto',
      'video': 'Video',
      'filters': 'Filter',
      'stickers': 'Aufkleber',
      'beauty': 'Schönheit',
      'reshape': 'Umformen',
      'makeup': 'Make-up',
      'templates': 'Vorlagen',
      'flash': 'Blitz',
      'flash_off': 'Blitz aus',
      'flash_on': 'Blitz an',
      'flash_auto': 'Auto-Blitz',
      'timer': 'Timer',
      'grid': 'Raster',
      'settings': 'Einstellungen',
      'save': 'Speichern',
      'share': 'Teilen',
      'retake': 'Neu aufnehmen',
      'use_photo': 'Foto verwenden',
      'no_face_detected': 'Kein Gesicht erkannt',
      'check_lighting': 'Bitte Beleuchtung verbessern',
      'tap_to_focus': 'Tippen zum Fokussieren',
      'swipe_for_filters': 'Wischen für Filter',
      'hold_to_record': 'Halten zum Aufnehmen',
      'beauty_level': 'Schönheitslevel',
      'skin_smooth': 'Haut glätten',
      'skin_whiten': 'Haut aufhellen',
      'eye_enlarge': 'Augen vergrößern',
      'face_slim': 'Gesicht verschlanken',
      'nose_slim': 'Nase verschlanken',
      'lips_enhance': 'Lippen verbessern',
      'gallery': 'Galerie',
      'switch_camera': 'Kamera wechseln',
    },
    'es': {
      'app_name': 'SnapShot Pro',
      'photo': 'Foto',
      'video': 'Video',
      'filters': 'Filtros',
      'stickers': 'Pegatinas',
      'beauty': 'Belleza',
      'reshape': 'Remodelar',
      'makeup': 'Maquillaje',
      'templates': 'Plantillas',
      'flash': 'Flash',
      'flash_off': 'Flash apagado',
      'flash_on': 'Flash encendido',
      'flash_auto': 'Flash automático',
      'timer': 'Temporizador',
      'grid': 'Cuadrícula',
      'settings': 'Ajustes',
      'save': 'Guardar',
      'share': 'Compartir',
      'retake': 'Repetir',
      'use_photo': 'Usar foto',
      'no_face_detected': 'Ningún rostro detectado',
      'check_lighting': 'Mejore la iluminación',
      'tap_to_focus': 'Toque para enfocar',
      'swipe_for_filters': 'Desliza para filtros',
      'hold_to_record': 'Mantén para grabar',
      'beauty_level': 'Nivel de belleza',
      'skin_smooth': 'Suavizar piel',
      'skin_whiten': 'Aclarar piel',
      'eye_enlarge': 'Agrandar ojos',
      'face_slim': 'Afinar rostro',
      'nose_slim': 'Afinar nariz',
      'lips_enhance': 'Mejorar labios',
      'gallery': 'Galería',
      'switch_camera': 'Cambiar cámara',
    },
    'pt': {
      'app_name': 'SnapShot Pro',
      'photo': 'Foto',
      'video': 'Vídeo',
      'filters': 'Filtros',
      'stickers': 'Adesivos',
      'beauty': 'Beleza',
      'reshape': 'Remodelar',
      'makeup': 'Maquiagem',
      'templates': 'Modelos',
      'flash': 'Flash',
      'flash_off': 'Flash desligado',
      'flash_on': 'Flash ligado',
      'flash_auto': 'Flash automático',
      'timer': 'Temporizador',
      'grid': 'Grade',
      'settings': 'Configurações',
      'save': 'Salvar',
      'share': 'Compartilhar',
      'retake': 'Refazer',
      'use_photo': 'Usar foto',
      'no_face_detected': 'Nenhum rosto detectado',
      'check_lighting': 'Melhore a iluminação',
      'tap_to_focus': 'Toque para focar',
      'swipe_for_filters': 'Deslize para filtros',
      'hold_to_record': 'Segure para gravar',
      'beauty_level': 'Nível de beleza',
      'skin_smooth': 'Suavizar pele',
      'skin_whiten': 'Clarear pele',
      'eye_enlarge': 'Aumentar olhos',
      'face_slim': 'Afinar rosto',
      'nose_slim': 'Afinar nariz',
      'lips_enhance': 'Realçar lábios',
      'gallery': 'Galeria',
      'switch_camera': 'Trocar câmera',
    },
  };
  
  String translate(String key) {
    return _translations[locale.languageCode]?[key] ?? 
           _translations['en']![key] ?? key;
  }
  
  // Accessors
  String get appName => translate('app_name');
  String get photo => translate('photo');
  String get video => translate('video');
  String get filters => translate('filters');
  String get stickers => translate('stickers');
  String get beauty => translate('beauty');
  String get reshape => translate('reshape');
  String get makeup => translate('makeup');
  String get templates => translate('templates');
  String get flash => translate('flash');
  String get flashOff => translate('flash_off');
  String get flashOn => translate('flash_on');
  String get flashAuto => translate('flash_auto');
  String get timer => translate('timer');
  String get grid => translate('grid');
  String get settings => translate('settings');
  String get save => translate('save');
  String get share => translate('share');
  String get retake => translate('retake');
  String get usePhoto => translate('use_photo');
  String get noFaceDetected => translate('no_face_detected');
  String get checkLighting => translate('check_lighting');
  String get tapToFocus => translate('tap_to_focus');
  String get swipeForFilters => translate('swipe_for_filters');
  String get holdToRecord => translate('hold_to_record');
  String get beautyLevel => translate('beauty_level');
  String get skinSmooth => translate('skin_smooth');
  String get skinWhiten => translate('skin_whiten');
  String get eyeEnlarge => translate('eye_enlarge');
  String get faceSlim => translate('face_slim');
  String get noseSlim => translate('nose_slim');
  String get lipsEnhance => translate('lips_enhance');
  String get gallery => translate('gallery');
  String get switchCamera => translate('switch_camera');
}

class _AppLocalizationsDelegate 
    extends LocalizationsDelegate<AppLocalizations> {
  const _AppLocalizationsDelegate();
  
  @override
  bool isSupported(Locale locale) {
    return ['ar', 'en', 'fr', 'de', 'es', 'pt'].contains(locale.languageCode);
  }
  
  @override
  Future<AppLocalizations> load(Locale locale) async {
    return AppLocalizations(locale);
  }
  
  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}
