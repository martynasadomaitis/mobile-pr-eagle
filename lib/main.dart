import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app/app.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  LicenseRegistry.addLicense(_fontLicenses);
  runApp(const ProviderScope(child: PrEagleApp()));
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
