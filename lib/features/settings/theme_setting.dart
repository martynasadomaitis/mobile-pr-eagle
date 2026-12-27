import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/stored_choice.dart';

/// The theme that the app shows now.
final themeProvider = NotifierProvider<StoredChoice<ThemeMode>, ThemeMode>(
  () => StoredChoice(StoredChoiceKey.theme, ThemeMode.values, ThemeMode.system),
);
