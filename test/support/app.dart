import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pr_eagle/app/app.dart';
import 'package:pr_eagle/git_providers/demo/demo_git_provider.dart';
import 'package:pr_eagle/git_providers/providers.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:shared_preferences_platform_interface/types.dart';

const portrait = Size(390, 844);
const landscape = Size(844, 390);

/// Storage that can act like a full phone.
base class FakeStorage extends InMemorySharedPreferencesAsync {
  FakeStorage() : super.empty();

  bool isFull = false;
  bool isBroken = false;

  @override
  Future<String?> getString(String key, SharedPreferencesOptions options) {
    if (isBroken) throw Exception('Cannot read');
    return super.getString(key, options);
  }

  @override
  Future<bool> setString(
    String key,
    String value,
    SharedPreferencesOptions options,
  ) async {
    if (isFull) throw Exception('No space left');
    return super.setString(key, value, options);
  }
}

/// Gives the app new, empty storage.
FakeStorage clearStorage() {
  final storage = FakeStorage();
  SharedPreferencesAsyncPlatform.instance = storage;
  return storage;
}

/// The storage that the app uses now.
FakeStorage get storage =>
    SharedPreferencesAsyncPlatform.instance! as FakeStorage;

/// Tests draw letters as wide boxes unless the real fonts are loaded.
Future<void> loadFonts() async {
  final manifest =
      jsonDecode(await rootBundle.loadString('FontManifest.json')) as List;
  for (final {'family': String family, 'fonts': List<dynamic> fonts}
      in manifest.cast<Map<String, dynamic>>()) {
    final loader = FontLoader(family);
    for (final font in fonts.cast<Map<String, dynamic>>()) {
      loader.addFont(rootBundle.load(font['asset'] as String));
    }
    await loader.load();
  }
}

/// Starts the whole app on demo data that answers at once.
Future<DemoGitProvider> openApp(
  WidgetTester tester, {
  Size size = portrait,
  double textScale = 1,
  FakeViewPadding padding = FakeViewPadding.zero,
  DemoGitProvider? provider,
  void Function(DemoGitProvider)? prepare,
}) async {
  clearStorage();
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  tester.view.padding = padding;
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearAllTestValues);
  provider ??= DemoGitProvider();
  prepare?.call(provider);
  await tester.pumpWidget(
    ProviderScope(
      retry: neverRetry,
      overrides: [gitProviderProvider.overrideWithValue(provider)],
      child: const PrEagleApp(),
    ),
  );
  await tester.pumpAndSettle();
  return provider;
}

Future<void> tapText(WidgetTester tester, String text) async {
  await tester.tap(find.textContaining(text).first);
  await tester.pumpAndSettle();
}

/// Pulls the visible list down to refresh it.
Future<void> pullDown(WidgetTester tester, Finder list) async {
  await tester.fling(list, const Offset(0, 400), 1000);
  await tester.pumpAndSettle();
}
