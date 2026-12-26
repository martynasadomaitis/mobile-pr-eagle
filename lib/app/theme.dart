import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// The colours of the light or the dark theme. The light ones are from the PR
/// Eagle design.
class AppColors {
  const AppColors._({
    required this.ink,
    required this.mutedInk,
    required this.ground,
    required this.surface,
    required this.divider,
    required this.outline,
    required this.link,
    required this.attention,
    required this.added,
    required this.addedGround,
    required this.removed,
    required this.removedGround,
    required this.modified,
    required this.modifiedGround,
    required this.renamedGround,
    required this.commentGround,
    required this.bar,
    required this.barRaised,
  });

  static const light = AppColors._(
    ink: onBright,
    mutedInk: Color(0xFF5C564F),
    ground: Color(0xFFEEF1F4),
    surface: Color(0xFFFFFFFF),
    divider: Color(0xFFD9DEE3),
    outline: Color(0xFF8A949D),
    link: Color(0xFF1A5A9E),
    attention: Color(0xFF8A4B00),
    added: Color(0xFF0F6B3A),
    addedGround: Color(0xFFDDF3E4),
    removed: Color(0xFFA62B1F),
    removedGround: Color(0xFFFBE3E0),
    modified: Color(0xFF6B4300),
    modifiedGround: Color(0xFFFFE9B8),
    renamedGround: Color(0xFFDCE9F7),
    commentGround: Color(0xFFFFF1CC),
    bar: Color(0xFF1B1815),
    barRaised: Color(0xFF3A3530),
  );

  static const dark = AppColors._(
    ink: Color(0xFFEDE8E2),
    mutedInk: Color(0xFFB3ABA2),
    ground: Color(0xFF0F0E0D),
    surface: Color(0xFF1A1816),
    divider: Color(0xFF38332F),
    outline: Color(0xFF8C857D),
    link: Color(0xFF8DBBF2),
    attention: Color(0xFFF2B65C),
    added: Color(0xFF7ED6A0),
    addedGround: Color(0xFF16301F),
    removed: Color(0xFFFF9E92),
    removedGround: Color(0xFF43211D),
    modified: Color(0xFFFFD98A),
    modifiedGround: Color(0xFF4A3510),
    renamedGround: Color(0xFF1E3248),
    commentGround: Color(0xFF33290F),
    bar: Color(0xFF2C2824),
    barRaised: Color(0xFF4A443E),
  );

  /// Text and icons, and what is filled to stand out from [surface].
  final Color ink;
  final Color mutedInk;

  /// Between and around the areas that have [surface] behind them.
  final Color ground;
  final Color surface;
  final Color divider;
  final Color outline;
  final Color link;
  final Color attention;
  final Color added;
  final Color addedGround;
  final Color removed;
  final Color removedGround;
  final Color modified;
  final Color modifiedGround;
  final Color renamedGround;

  /// Behind comments between lines of code.
  final Color commentGround;

  /// Toolbars and headers, which are dark in both themes.
  final Color bar;
  final Color barRaised;

  static const onBar = Color(0xFFFFFFFF);
  static const onBarMuted = Color(0xFFD8D2CB);
  static const addedOnBar = Color(0xFF8FE0AE);
  static const removedOnBar = Color(0xFFFFB1A6);
  static const beak = Color(0xFFFFC22E);

  /// Text on [beak] and on other colours that are bright in both themes.
  static const onBright = Color(0xFF1B1815);
}

extension ThemeColors on BuildContext {
  bool get isDark => Theme.of(this).brightness == Brightness.dark;

  AppColors get colors => isDark ? AppColors.dark : AppColors.light;

  /// How the phone's own bars look around a screen with a dark bar at the top.
  SystemUiOverlayStyle get phoneBars => SystemUiOverlayStyle.light.copyWith(
    systemNavigationBarIconBrightness: isDark
        ? Brightness.light
        : Brightness.dark,
  );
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

ThemeData buildTheme([Brightness brightness = Brightness.light]) {
  final isDark = brightness == Brightness.dark;
  final colors = isDark ? AppColors.dark : AppColors.light;
  final scheme = ColorScheme(
    brightness: brightness,
    primary: AppColors.beak,
    onPrimary: AppColors.onBright,
    secondary: colors.link,
    onSecondary: colors.surface,
    surface: colors.surface,
    onSurface: colors.ink,
    onSurfaceVariant: colors.mutedInk,
    outlineVariant: colors.divider,
    error: colors.removed,
    onError: colors.surface,
    // Short messages at the bottom are dark in both themes.
    inverseSurface: isDark ? colors.barRaised : colors.bar,
    onInverseSurface: AppColors.onBar,
  );
  return ThemeData(
    colorScheme: scheme,
    fontFamily: AppFonts.ui,
    scaffoldBackgroundColor: colors.ground,
    dividerColor: colors.divider,
  );
}
