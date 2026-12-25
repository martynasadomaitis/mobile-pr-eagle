import 'package:flutter/material.dart';

/// Colours from the PR Eagle design.
abstract final class AppColors {
  static const ink = Color(0xFF1B1815);
  static const inkRaised = Color(0xFF3A3530);
  static const mutedInk = Color(0xFF5C564F);
  static const onInkMuted = Color(0xFFD8D2CB);
  static const ground = Color(0xFFEEF1F4);
  static const surface = Color(0xFFFFFFFF);
  static const divider = Color(0xFFD9DEE3);
  static const outline = Color(0xFF8A949D);
  static const beak = Color(0xFFFFC22E);
  static const link = Color(0xFF1A5A9E);
  static const attention = Color(0xFF8A4B00);
  static const added = Color(0xFF0F6B3A);
  static const addedGround = Color(0xFFDDF3E4);
  static const addedOnInk = Color(0xFF8FE0AE);
  static const removed = Color(0xFFA62B1F);
  static const removedOnInk = Color(0xFFFFB1A6);
  static const removedGround = Color(0xFFFBE3E0);

  /// Behind comments between lines of code.
  static const commentGround = Color(0xFFFFF1CC);
}

abstract final class AppFonts {
  static const ui = 'Archivo';
  static const code = 'JetBrains Mono';

  /// The code font can merge characters, such as <= into one sign. A review
  /// needs to show exactly what was typed.
  static const codeFeatures = [
    FontFeature.disable('calt'),
    FontFeature.disable('liga'),
  ];
}

ThemeData buildTheme() {
  const colors = ColorScheme.light(
    primary: AppColors.beak,
    onPrimary: AppColors.ink,
    secondary: AppColors.link,
    onSecondary: AppColors.surface,
    surface: AppColors.surface,
    onSurface: AppColors.ink,
    onSurfaceVariant: AppColors.mutedInk,
    outlineVariant: AppColors.divider,
    error: AppColors.removed,
    onError: AppColors.surface,
  );
  return ThemeData(
    colorScheme: colors,
    fontFamily: AppFonts.ui,
    scaffoldBackgroundColor: AppColors.ground,
    dividerColor: AppColors.divider,
    appBarTheme: const AppBarTheme(
      backgroundColor: AppColors.ink,
      foregroundColor: AppColors.surface,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleTextStyle: TextStyle(
        fontFamily: AppFonts.ui,
        fontSize: 24,
        fontWeight: FontWeight.w700,
        color: AppColors.surface,
      ),
    ),
  );
}
