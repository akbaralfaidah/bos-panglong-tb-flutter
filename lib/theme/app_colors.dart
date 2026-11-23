// lib/theme/app_colors.dart
import 'package:flutter/material.dart';

/// Adaptive Multi-Color Design System Tokens (Royal Blue, Emerald, Rose Berry, Soft Violet, Cyan — Zero Orange)
/// Mendukung Mode Terang dan Mode Gelap secara otomatis lintas seluruh layar.
class AppColors {
  static bool _isDark = false;
  static bool get isDark => _isDark;

  static void setDarkMode(bool dark) {
    _isDark = dark;
  }

  // --- CORE BRAND COLORS (STABIL DI TERANG & GELAP) ---
  static const Color primaryNavy = Color(0xFF1D4ED8); // Friendly Royal Blue 700
  static const Color secondaryNavy = Color(0xFF2563EB); // Vibrant Royal Blue 600
  static const Color accentGold = Color(0xFFFFFFFF);
  static const Color accentAmberBright = Color(0xFFBFDBFE); // Soft Sky Highlight
  static const Color pureWhite = Color(0xFFFFFFFF); // Selalu putih untuk teks di atas warna Navy/Tombol

  // --- ADAPTIVE SURFACES & INK (OTOMATIS IKUT LIGHT / DARK MODE) ---
  static Color get cardSurface =>
      _isDark ? const Color(0xFF151F32) : const Color(0xFFFFFFFF);
  static Color get backgroundWhite =>
      _isDark ? const Color(0xFF0F172A) : const Color(0xFFF9FAFC);
  static Color get liquidBackground =>
      _isDark ? const Color(0xFF0B1120) : const Color(0xFFF6F7FB);
  static Color get surfaceGrey =>
      _isDark ? const Color(0xFF1E293B) : const Color(0xFFF1F5F9);
  static Color get borderLight =>
      _isDark ? const Color(0xFF293548) : const Color(0xFFE5E7EB);
  static const Color borderDark = Color(0xFF2563EB);

  static Color get textDark =>
      _isDark ? const Color(0xFFF1F5F9) : const Color(0xFF111827);
  static Color get textGrey =>
      _isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B);
  static Color get primaryInk =>
      _isDark ? const Color(0xFF93C5FD) : const Color(0xFF1D4ED8);

  // --- HERO & DEPTH TOKENS ---
  static const Color cardNavyStart = Color(0xFF2563EB);
  static const Color cardNavyEnd = Color(0xFF1D4ED8);
  static const Color navyGlassStart = Color(0xFF1D4ED8);
  static const Color navyGlassMid = Color(0xFF2563EB);
  static const Color navyGlassEnd = Color(0xFF0D9488);

  // --- LEGACY & ACCENT TOKENS ---
  static const Color cobaltCanopyStart = Color(0xFF1D4ED8);
  static const Color cobaltCanopyMid = Color(0xFF2563EB);
  static const Color cobaltCanopyEnd = Color(0xFF0D9488);
  static const Color blueprintGridMinor = Color(0x00000000);
  static const Color blueprintGridMajor = Color(0x00000000);
  static const Color blueprintGridDark = Color(0x00000000);
  static const Color menuTealDark = Color(0xFF047857);

  // --- HARMONIOUS MULTI-COLOR SEMANTIC TOKENS (ZERO ORANGE) ---
  // 1. Fresh Emerald / Mint (Stok Masuk, Gudang, Kayu & Reng, Profit)
  static Color get menuTealBg =>
      _isDark ? const Color(0xFF0D2E26) : const Color(0xFFECFDF5);
  static const Color menuTealIcon = Color(0xFF059669);
  static Color get menuEmeraldBorder =>
      _isDark ? const Color(0xFF145343) : const Color(0xFFC6F6E2);
  static Color get menuEmeraldTint =>
      _isDark ? const Color(0xFF102A24) : const Color(0xFFF2FDF8);

  // 2. Soft Plum Violet (Piutang, Titipan, Riwayat, Pengaturan)
  static Color get menuAmberBg =>
      _isDark ? const Color(0xFF241A3D) : const Color(0xFFF5F3FF);
  static const Color menuAmberIcon = Color(0xFF7C3AED);
  static Color get menuVioletBorder =>
      _isDark ? const Color(0xFF3D2A6B) : const Color(0xFFE4DCFE);
  static Color get menuVioletTint =>
      _isDark ? const Color(0xFF1F1836) : const Color(0xFFF8F6FF);

  // 3. Friendly Royal Blue (Omset, Kasir, Bangunan, Laporan)
  static Color get menuBlueBg =>
      _isDark ? const Color(0xFF13264A) : const Color(0xFFEFF6FF);
  static const Color menuBlueIcon = Color(0xFF2563EB);
  static Color get menuBlueBorder =>
      _isDark ? const Color(0xFF1E3F7A) : const Color(0xFFD6E7FF);
  static Color get menuBlueTint =>
      _isDark ? const Color(0xFF122140) : const Color(0xFFF3F8FF);

  // 4. Warm Berry Rose (Operasional / Biaya, Modal, Keluar, Stok Menipis)
  static Color get menuRoseBg =>
      _isDark ? const Color(0xFF351422) : const Color(0xFFFFF1F2);
  static const Color menuRoseIcon = Color(0xFFE11D48);
  static Color get menuRoseBorder =>
      _isDark ? const Color(0xFF5B1E35) : const Color(0xFFFFDCE2);
  static Color get menuRoseTint =>
      _isDark ? const Color(0xFF2E1220) : const Color(0xFFFFF5F6);

  // 5. Ocean Cyan Teal (Pelanggan, Shift Kasir, Ringkasan Sekunder)
  static Color get menuCyanBg =>
      _isDark ? const Color(0xFF0E2C36) : const Color(0xFFECFEFF);
  static const Color menuCyanIcon = Color(0xFF0891B2);
  static Color get menuCyanBorder =>
      _isDark ? const Color(0xFF154A59) : const Color(0xFFCFFAFE);

  // Indigo alias
  static Color get menuIndigoBg =>
      _isDark ? const Color(0xFF241A3D) : const Color(0xFFF5F3FF);
  static const Color menuIndigoIcon = Color(0xFF7C3AED);

  static const Color statusGreen = Color(0xFF059669);
  static const Color statusRed = Color(0xFFE11D48);

  /// Kartu terang/gelap nyaman di mata dengan elevasi lembut natural
  static BoxDecoration liquidGlassCard({
    Color? tint,
    double radius = 20,
    Color? borderColor,
    double borderWidth = 1.1,
  }) {
    final Color baseSurface = cardSurface;
    final Color softBg = tint != null
        ? Color.alphaBlend(
            tint.withValues(alpha: _isDark ? 0.14 : 0.05),
            baseSurface,
          )
        : baseSurface;

    final Color resolvedBorder = borderColor ??
        (tint != null
            ? Color.alphaBlend(
                tint.withValues(alpha: _isDark ? 0.34 : 0.22),
                borderLight,
              )
            : (_isDark ? const Color(0xFF273449) : const Color(0xFFE6E9F2)));

    return BoxDecoration(
      gradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          softBg,
          baseSurface,
        ],
      ),
      borderRadius: BorderRadius.circular(radius),
      border: Border.all(
        color: resolvedBorder,
        width: borderWidth,
      ),
      boxShadow: _isDark
          ? const [
              BoxShadow(
                color: Color(0x40020617),
                blurRadius: 16,
                offset: Offset(0, 6),
              ),
            ]
          : const [
              BoxShadow(
                color: Color(0x0A0F172A),
                blurRadius: 14,
                offset: Offset(0, 4),
              ),
              BoxShadow(
                color: Color(0x050F172A),
                blurRadius: 2,
                offset: Offset(0, 1),
              ),
            ],
    );
  }

  /// Kartu Royal Sapphire Luminous Glass (untuk Produk di Kasir, Gudang, & Hero)
  static BoxDecoration liquidNavyCard({
    double radius = 18,
    Color? borderColor,
    double borderWidth = 1.4,
    bool isDimmed = false,
  }) {
    final List<Color> cardColors = isDimmed
        ? const [
            Color(0xFF475569),
            Color(0xFF334155),
          ]
        : const [
            Color(0xFF244BC5),
            Color(0xFF1E3A8A),
          ];

    return BoxDecoration(
      gradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: cardColors,
      ),
      borderRadius: BorderRadius.circular(radius),
      border: Border.all(
        color: borderColor ??
            (isDimmed
                ? Colors.white.withValues(alpha: 0.24)
                : const Color(0xFF93C5FD).withValues(alpha: 0.45)),
        width: borderWidth,
      ),
      boxShadow: [
        BoxShadow(
          color: (isDimmed ? const Color(0xFF1E293B) : primaryNavy)
              .withValues(alpha: _isDark ? 0.34 : 0.16),
          blurRadius: 10,
          offset: const Offset(0, 4),
        ),
      ],
    );
  }

  /// Header Royal Sapphire terang & modern
  static BoxDecoration liquidNavyHeader({double bottomRadius = 26}) {
    return BoxDecoration(
      gradient: const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        stops: [0.0, 0.55, 1.0],
        colors: [
          navyGlassStart,
          navyGlassMid,
          navyGlassEnd,
        ],
      ),
      borderRadius: bottomRadius > 0
          ? BorderRadius.vertical(bottom: Radius.circular(bottomRadius))
          : null,
      border: Border(
        bottom: BorderSide(
          color: const Color(0xFF93C5FD).withValues(alpha: 0.35),
          width: 1.2,
        ),
      ),
      boxShadow: const [
        BoxShadow(
          color: Color(0x1E1E3A8A),
          blurRadius: 14,
          offset: Offset(0, 5),
        ),
      ],
    );
  }

  /// Pill filter frosted di atas header Royal Sapphire
  static BoxDecoration glassFilterPill({
    required bool isSelected,
    Color activeColor = accentGold,
  }) {
    return BoxDecoration(
      color: isSelected
          ? activeColor
          : Colors.white.withValues(alpha: 0.16),
      borderRadius: BorderRadius.circular(20),
      border: Border.all(
        color: isSelected
            ? Colors.white.withValues(alpha: 0.85)
            : Colors.white.withValues(alpha: 0.35),
        width: isSelected ? 1.3 : 1.0,
      ),
    );
  }
}
