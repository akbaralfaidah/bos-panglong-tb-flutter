import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:bos_panglong_app/helpers/theme_controller.dart';
import 'package:bos_panglong_app/theme/app_colors.dart';
import 'package:bos_panglong_app/widgets/bos_logo_whoosh.dart';

void main() {
  group('ThemeController & Adaptive Dark Mode AppColors', () {
    tearDown(() {
      AppColors.setDarkMode(false);
    });

    test('resolves dark mode automatically from system brightness and manual overrides', () {
      expect(
        ThemeController.resolveIsDark(
          mode: ThemeMode.system,
          platformBrightness: Brightness.dark,
        ),
        isTrue,
      );
      expect(
        ThemeController.resolveIsDark(
          mode: ThemeMode.system,
          platformBrightness: Brightness.light,
        ),
        isFalse,
      );
      expect(
        ThemeController.resolveIsDark(
          mode: ThemeMode.dark,
          platformBrightness: Brightness.light,
        ),
        isTrue,
      );
      expect(
        ThemeController.resolveIsDark(
          mode: ThemeMode.light,
          platformBrightness: Brightness.dark,
        ),
        isFalse,
      );
    });

    test('encodes and decodes ThemeMode cleanly with system default', () {
      expect(ThemeController.encodeMode(ThemeMode.system), 'system');
      expect(ThemeController.encodeMode(ThemeMode.light), 'light');
      expect(ThemeController.encodeMode(ThemeMode.dark), 'dark');

      expect(ThemeController.decodeMode('light'), ThemeMode.light);
      expect(ThemeController.decodeMode('dark'), ThemeMode.dark);
      expect(ThemeController.decodeMode('system'), ThemeMode.system);
      expect(ThemeController.decodeMode(null), ThemeMode.system);
      expect(ThemeController.decodeMode('unknown'), ThemeMode.system);
    });

    test('AppColors adapts surface and text tokens while preserving pureWhite for button ink', () {
      AppColors.setDarkMode(false);
      expect(AppColors.liquidBackground, const Color(0xFFF6F7FB));
      expect(AppColors.cardSurface, const Color(0xFFFFFFFF));
      expect(AppColors.textDark, const Color(0xFF111827));
      expect(AppColors.pureWhite, const Color(0xFFFFFFFF));

      AppColors.setDarkMode(true);
      expect(AppColors.liquidBackground, const Color(0xFF0B1120));
      expect(AppColors.cardSurface, const Color(0xFF151F32));
      expect(AppColors.textDark, const Color(0xFFF1F5F9));
      expect(AppColors.pureWhite, const Color(0xFFFFFFFF));
    });
  });

  group('BosLogoWhoosh - Animasi Logo Pilihan 1', () {
    testWidgets('renders smoothly across full whoosh assembly intro without errors', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            backgroundColor: Color(0xFF1D4ED8),
            body: Center(
              child: BosLogoWhoosh(
                size: 180,
                introDuration: Duration(milliseconds: 1200),
                loopIdleFloat: false,
              ),
            ),
          ),
        ),
      );

      expect(find.byType(BosLogoWhoosh), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 500));
      expect(tester.takeException(), isNull);
    });
  });
}
