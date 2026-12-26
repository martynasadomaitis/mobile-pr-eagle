import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The theme that was on this phone when the app started.
final storedThemeProvider = Provider<ThemeMode>((_) => ThemeMode.system);

/// The theme that the app shows now.
final themeProvider = NotifierProvider<ThemeSetting, ThemeMode>(
  ThemeSetting.new,
);

class ThemeSetting extends Notifier<ThemeMode> {
  static const _key = 'theme';

  @override
  ThemeMode build() => ref.watch(storedThemeProvider);

  /// The stored choice. The app waits for it before it draws anything, so that
  /// it does not start in one theme and change to the other.
  static Future<ThemeMode> read() async {
    try {
      final stored = await SharedPreferencesAsync().getString(_key);
      return ThemeMode.values.asNameMap()[stored] ?? ThemeMode.system;
    } on Object {
      return ThemeMode.system;
    }
  }

  Future<void> choose(ThemeMode mode) async {
    state = mode;
    try {
      await SharedPreferencesAsync().setString(_key, mode.name);
    } on Object {
      // Still applies until the app closes.
    }
  }
}
