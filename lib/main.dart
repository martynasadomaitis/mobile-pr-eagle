import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app/app.dart';
import 'app/widgets/load_error.dart';
import 'features/reviewed_files/reviewed_files.dart';
import 'features/settings/theme_setting.dart';
import 'git_providers/account.dart';
import 'git_providers/providers.dart';
import 'git_providers/session.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  LicenseRegistry.addLicense(_fontLicenses);
  // Flutter would leave a grey area without a word.
  if (kReleaseMode) ErrorWidget.builder = (_) => const BrokenPart();
  unawaited(ReviewedFiles.deleteOld());
  // Takes a moment, so the app does not show the sign-in screen or another
  // theme first.
  final (account, theme) = await (
    const AccountStorage().read(),
    ThemeSetting.read(),
  ).wait;
  runApp(
    ProviderScope(
      retry: neverRetry,
      overrides: [
        storedAccountProvider.overrideWithValue(account),
        storedThemeProvider.overrideWithValue(theme),
      ],
      child: const PrEagleApp(),
    ),
  );
}

Stream<LicenseEntry> _fontLicenses() async* {
  const files = {
    'Archivo': 'assets/fonts/Archivo-OFL.txt',
    'JetBrains Mono': 'assets/fonts/JetBrainsMono-OFL.txt',
  };
  for (final MapEntry(key: font, value: path) in files.entries) {
    yield LicenseEntryWithLineBreaks([font], await rootBundle.loadString(path));
  }
}
