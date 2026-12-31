import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:animations/animations.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:get/get.dart';
import 'package:google_fonts/google_fonts.dart';
import 'screens/splash_screen.dart';
import 'helpers/app_orientation_policy.dart';
import 'helpers/owner_realtime_notifier.dart';
import 'helpers/theme_controller.dart';
import 'theme/app_colors.dart';
import 'firebase_options.dart';

import 'package:flutter/foundation.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  try {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
      await Firebase.initializeApp(
        options: DefaultFirebaseOptions.currentPlatform,
      );
    } else {
      await Firebase.initializeApp();
    }
    if (!kIsWeb &&
        (defaultTargetPlatform == TargetPlatform.android ||
            defaultTargetPlatform == TargetPlatform.iOS)) {
      try {
        FirebaseMessaging.onBackgroundMessage(
          ownerFcmBackgroundMessageHandler,
        );
        await FirebaseMessaging.instance
            .setForegroundNotificationPresentationOptions(
          alert: true,
          badge: true,
          sound: true,
        );
      } catch (fcmErr) {
        debugPrint("FCM init skipped (safe on sideloaded iOS): $fcmErr");
      }
    }
  } catch (e) {
    debugPrint("Firebase init error: $e");
  }

  await ThemeController().init();
  await AppOrientationPolicy.applyForCurrentDisplay();

  runApp(const BosPanglongApp());
}

class BosPanglongApp extends StatefulWidget {
  const BosPanglongApp({super.key});

  @override
  State<BosPanglongApp> createState() => _BosPanglongAppState();
}

class _BosPanglongAppState extends State<BosPanglongApp>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      AppOrientationPolicy.applyForCurrentDisplay();
    });
  }

  @override
  void didChangeMetrics() {
    super.didChangeMetrics();
    AppOrientationPolicy.applyForCurrentDisplay();
  }

  @override
  void didChangePlatformBrightness() {
    super.didChangePlatformBrightness();
    if (mounted) {
      setState(() {});
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  ThemeData _buildTheme({required bool dark}) {
    final Color scaffoldBg =
        dark ? const Color(0xFF0B1120) : const Color(0xFFF6F7FB);
    final Color surface =
        dark ? const Color(0xFF151F32) : const Color(0xFFFFFFFF);
    final Color inputFill =
        dark ? const Color(0xFF1E293B) : const Color(0xFFFFFFFF);
    final Color border =
        dark ? const Color(0xFF293548) : const Color(0xFFE5E7EB);
    final Color inkPrimary =
        dark ? const Color(0xFFF1F5F9) : const Color(0xFF111827);
    final Color inkMuted =
        dark ? const Color(0xFF94A3B8) : const Color(0xFF64748B);

    final baseTextTheme = GoogleFonts.plusJakartaSansTextTheme(
      dark ? ThemeData.dark().textTheme : ThemeData.light().textTheme,
    );

    final ColorScheme scheme = ColorScheme.fromSeed(
      seedColor: AppColors.secondaryNavy,
      brightness: dark ? Brightness.dark : Brightness.light,
      surface: surface,
    );

    return ThemeData(
      useMaterial3: true,
      brightness: dark ? Brightness.dark : Brightness.light,
      scaffoldBackgroundColor: scaffoldBg,
      cardColor: surface,
      canvasColor: surface,
      colorScheme: scheme,
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          TargetPlatform.android: SharedAxisPageTransitionsBuilder(
            transitionType: SharedAxisTransitionType.horizontal,
          ),
          TargetPlatform.iOS: SharedAxisPageTransitionsBuilder(
            transitionType: SharedAxisTransitionType.horizontal,
          ),
          TargetPlatform.windows: SharedAxisPageTransitionsBuilder(
            transitionType: SharedAxisTransitionType.horizontal,
          ),
          TargetPlatform.macOS: SharedAxisPageTransitionsBuilder(
            transitionType: SharedAxisTransitionType.horizontal,
          ),
          TargetPlatform.linux: SharedAxisPageTransitionsBuilder(
            transitionType: SharedAxisTransitionType.horizontal,
          ),
        },
      ),
      textTheme: baseTextTheme.apply(
        bodyColor: inkPrimary,
        displayColor: inkPrimary,
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: surface,
        elevation: 0,
        scrolledUnderElevation: 0,
        iconTheme: IconThemeData(
          color: dark ? const Color(0xFF93C5FD) : AppColors.primaryNavy,
        ),
        titleTextStyle: GoogleFonts.plusJakartaSans(
          color: inkPrimary,
          fontSize: 17.5,
          fontWeight: FontWeight.w800,
          letterSpacing: -0.3,
        ),
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        color: surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(color: border, width: 1.2),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: surface,
        elevation: 16,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(24),
          side: BorderSide(color: border, width: 1.2),
        ),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: surface,
        elevation: 10,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(color: border, width: 1.1),
        ),
      ),
      dropdownMenuTheme: DropdownMenuThemeData(
        menuStyle: MenuStyle(
          backgroundColor: WidgetStatePropertyAll(surface),
          shape: WidgetStatePropertyAll(
            RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(18),
              side: BorderSide(color: border, width: 1.1),
            ),
          ),
        ),
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: inputFill,
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: BorderSide(color: border),
          ),
        ),
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: Colors.transparent,
        elevation: 0,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: inputFill,
        labelStyle: TextStyle(color: inkMuted),
        hintStyle: TextStyle(color: inkMuted),
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: border, width: 1.2),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: border, width: 1.2),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(
            color: AppColors.secondaryNavy,
            width: 1.8,
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<ThemeMode>(
      valueListenable: ThemeController().modeNotifier,
      builder: (context, themeMode, _) {
        final Brightness platformBrightness =
            WidgetsBinding.instance.platformDispatcher.platformBrightness;
        final bool resolvedDark = ThemeController.resolveIsDark(
          mode: themeMode,
          platformBrightness: platformBrightness,
        );
        AppColors.setDarkMode(resolvedDark);

        return AnnotatedRegion<SystemUiOverlayStyle>(
          value: SystemUiOverlayStyle(
            statusBarColor: Colors.transparent,
            statusBarIconBrightness:
                resolvedDark ? Brightness.light : Brightness.dark,
            systemNavigationBarColor: resolvedDark
                ? const Color(0xFF0B1120)
                : Colors.white,
            systemNavigationBarIconBrightness:
                resolvedDark ? Brightness.light : Brightness.dark,
          ),
          child: GetMaterialApp(
            title: 'Bos Depot & TB',
            debugShowCheckedModeBanner: false,
            themeMode: themeMode,
            theme: _buildTheme(dark: false),
            darkTheme: _buildTheme(dark: true),
            builder: (context, child) {
              final bool isDarkNow =
                  Theme.of(context).brightness == Brightness.dark;
              AppColors.setDarkMode(isDarkNow);
              return child ?? const SizedBox.shrink();
            },
            home: const SplashScreen(),
          ),
        );
      },
    );
  }
}
