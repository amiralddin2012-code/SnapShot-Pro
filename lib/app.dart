import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:provider/provider.dart';
import 'package:snapshot_pro/core/providers/app_provider.dart';
import 'package:snapshot_pro/core/theme/app_theme.dart';
import 'package:snapshot_pro/features/camera/camera_screen.dart';
import 'package:snapshot_pro/l10n/app_localizations.dart';

class SnapShotProApp extends StatelessWidget {
  const SnapShotProApp({super.key});

  @override
  Widget build(BuildContext context) {
    final appProvider = context.watch<AppProvider>();
    
    return MaterialApp(
      title: 'SnapShot Pro',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.lightTheme,
      darkTheme: AppTheme.darkTheme,
      themeMode: ThemeMode.dark,
      
      // دعم 6 لغات
      locale: appProvider.currentLocale,
      supportedLocales: const [
        Locale('ar'),    // العربية
        Locale('en'),    // English
        Locale('fr'),    // Français
        Locale('de'),    // Deutsch
        Locale('es'),    // Español
        Locale('pt'),    // Português
      ],
      localeResolutionCallback: (locale, supportedLocales) {
        for (var supportedLocale in supportedLocales) {
          if (supportedLocale.languageCode == locale?.languageCode) {
            return supportedLocale;
          }
        }
        return supportedLocales.first;
      },
      
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      
      home: const CameraScreen(),
    );
  }
}
