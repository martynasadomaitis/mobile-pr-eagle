import 'package:flutter/material.dart';

/// Colours from the PR Eagle design.
abstract final class AppColors {
  static const ink = Color(0xFF1B1815);
  static const mutedInk = Color(0xFF5C564F);
  static const onInkMuted = Color(0xFFD8D2CB);
  static const ground = Color(0xFFEEF1F4);
  static const surface = Color(0xFFFFFFFF);
  static const divider = Color(0xFFD9DEE3);
  static const beak = Color(0xFFFFC22E);
  static const link = Color(0xFF1A5A9E);
  static const added = Color(0xFF0F6B3A);
  static const addedGround = Color(0xFFDDF3E4);
  static const removed = Color(0xFFA62B1F);
  static const removedGround = Color(0xFFFBE3E0);
}

abstract final class AppFonts {
  static const ui = 'Archivo';
  static const code = 'JetBrains Mono';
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
