// lib/core/theme/theme_helper.dart
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'app_colors.dart';
import 'theme_controller.dart';

/// The colours of one theme. Every screen reads its colours from here, so
/// each theme (Light, Dark, Blush, Midnight) looks different on every screen.
class _Palette {
  const _Palette({
    required this.background,
    required this.card,
    required this.surface,
    required this.border,
    required this.lightPink,
    required this.text,
    required this.mutedText,
  });

  final Color background;
  final Color card;
  final Color surface;
  final Color border;
  final Color lightPink;
  final Color text;
  final Color mutedText;
}

const _lightPalette = _Palette(
  background: AppColors.background,
  card: AppColors.card,
  surface: AppColors.surface,
  border: AppColors.border,
  lightPink: AppColors.lightPink,
  text: AppColors.darkText,
  mutedText: AppColors.mutedText,
);

const _blushPalette = _Palette(
  background: Color(0xFFFBE4EE),
  card: Color(0xFFFFF6F9),
  surface: Color(0xFFFBE4EE),
  border: Color(0xFFF0C4D5),
  lightPink: Color(0xFFF9D3E2),
  text: AppColors.darkText,
  mutedText: Color(0xFF9B6D80),
);

const _darkPalette = _Palette(
  background: AppColors.darkBackground,
  card: AppColors.darkCard,
  surface: AppColors.darkSurface,
  border: AppColors.darkBorder,
  lightPink: AppColors.darkLightPink,
  text: AppColors.darkText_dark,
  mutedText: AppColors.darkMutedText,
);

const _midnightPalette = _Palette(
  background: Color(0xFF12061A),
  card: Color(0xFF1F0D2B),
  surface: Color(0xFF170821),
  border: Color(0xFF3D2150),
  lightPink: Color(0xFF2B1239),
  text: Color(0xFFF3E6FA),
  mutedText: Color(0xFF9E86A8),
);

class ThemeHelper {
  final BuildContext context;

  ThemeHelper(this.context);

  bool get isDark => Theme.of(context).brightness == Brightness.dark;

  _Palette get _p {
    if (!Get.isRegistered<ThemeController>()) {
      return isDark ? _darkPalette : _lightPalette;
    }
    switch (Get.find<ThemeController>().choice.value) {
      case AppThemeChoice.light:
        return _lightPalette;
      case AppThemeChoice.dark:
        return _darkPalette;
      case AppThemeChoice.blush:
        return _blushPalette;
      case AppThemeChoice.midnight:
        return _midnightPalette;
      case AppThemeChoice.system:
        return isDark ? _darkPalette : _lightPalette;
    }
  }

  // Container/Card colors
  Color get cardColor => _p.card;
  Color get surfaceColor => _p.surface;
  Color get backgroundColor => _p.background;
  Color get borderColor => _p.border;
  Color get lightPinkColor => _p.lightPink;

  // Text colors
  Color get textColor => _p.text;
  Color get mutedTextColor => _p.mutedText;

  // Grey scale replacements (softer dark greys)
  Color grey50() => isDark ? const Color(0xFF1A1518) : Colors.grey[50]!;
  Color grey100() => isDark ? const Color(0xFF221C20) : Colors.grey[100]!;
  Color grey200() => isDark ? const Color(0xFF2D2428) : Colors.grey[200]!;
  Color grey300() => isDark ? const Color(0xFF3D3438) : Colors.grey[300]!;
  Color grey400() => isDark ? const Color(0xFF5D5458) : Colors.grey[400]!;
  Color grey500() => isDark ? const Color(0xFF8D8488) : Colors.grey[500]!;
  Color grey600() => isDark ? const Color(0xFFADA4A8) : Colors.grey[600]!;
  Color grey800() => isDark ? const Color(0xFFDDD4D8) : Colors.grey[800]!;

  // Shadow
  BoxShadow get cardShadow => BoxShadow(
    color: isDark
        ? Colors.black.withValues(alpha: 0.3)
        : AppColors.primaryPink.withValues(alpha: 0.05),
    blurRadius: 10,
    offset: const Offset(0, 4),
  );

  BoxShadow get softShadow => BoxShadow(
    color: isDark
        ? Colors.black.withValues(alpha: 0.2)
        : AppColors.primaryPink.withValues(alpha: 0.08),
    blurRadius: 8,
    offset: const Offset(0, 2),
  );
}