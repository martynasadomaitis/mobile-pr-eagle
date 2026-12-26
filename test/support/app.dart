import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/test/test_flutter_secure_storage_platform.dart';
import 'package:flutter_secure_storage_platform_interface/flutter_secure_storage_platform_interface.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pr_eagle/app/app.dart';
import 'package:pr_eagle/core/highlight/highlighter.dart';
import 'package:pr_eagle/git_providers/account.dart';
import 'package:pr_eagle/git_providers/demo/demo_git_provider.dart';
import 'package:pr_eagle/git_providers/providers.dart';
import 'package:pr_eagle/git_providers/session.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:shared_preferences_platform_interface/types.dart';

import 'fake_bitbucket.dart';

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

  @override
  Future<bool> setBool(
    String key,
    bool value,
    SharedPreferencesOptions options,
  ) {
    if (isFull) throw Exception('No space left');
    return super.setBool(key, value, options);
  }

  @override
  Future<Map<String, Object>> getPreferences(
    GetPreferencesParameters parameters,
    SharedPreferencesOptions options,
  ) {
    if (isBroken) throw Exception('Cannot read');
    return super.getPreferences(parameters, options);
  }
}

/// Storage for the account, which can also be broken.
class SafeStorage extends TestFlutterSecureStoragePlatform {
  SafeStorage() : super({});

  bool isBroken = false;

  static SafeStorage get current =>
      FlutterSecureStoragePlatform.instance as SafeStorage;

  @override
  Future<void> write({
    required String key,
    required String value,
    required Map<String, String> options,
  }) async {
    if (isBroken) throw PlatformException(code: 'broken');
    await super.write(key: key, value: value, options: options);
  }

  @override
  Future<void> delete({
    required String key,
    required Map<String, String> options,
  }) async {
    if (isBroken) throw PlatformException(code: 'broken');
    await super.delete(key: key, options: options);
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

/// Gives the screen a size that [tester] resets after the test.
void setScreen(
  WidgetTester tester, {
  Size size = portrait,
  double textScale = 1,
  FakeViewPadding padding = FakeViewPadding.zero,
}) {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  tester.view.padding = padding;
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearAllTestValues);
}

/// Work in the background never ends in a test.
final colorsAtOnce = highlightProvider.overrideWithValue(
  (code, language) async => highlight(code, language),
);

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
  setScreen(tester, size: size, textScale: textScale, padding: padding);
  provider ??= DemoGitProvider();
  prepare?.call(provider);
  await tester.pumpWidget(
    ProviderScope(
      retry: neverRetry,
      overrides: [
        sessionProvider.overrideWithBuild(
          (_, _) => const Session(isDemo: true),
        ),
        gitProviderProvider.overrideWithValue(provider),
        colorsAtOnce,
      ],
      child: const PrEagleApp(),
    ),
  );
  await tester.pumpAndSettle();
  return provider;
}

/// Starts the whole app with [site] as Bitbucket. Without a [stored] account,
/// nobody is signed in.
Future<void> openBitbucket(
  WidgetTester tester,
  FakeBitbucket site, {
  Account? stored,
  Size size = portrait,
  double textScale = 1,
}) async {
  clearStorage();
  FlutterSecureStoragePlatform.instance = SafeStorage();
  if (stored != null) await const AccountStorage().write(stored);
  setScreen(tester, size: size, textScale: textScale);
  await tester.pumpWidget(
    ProviderScope(
      retry: neverRetry,
      overrides: [
        storedAccountProvider.overrideWithValue(
          await const AccountStorage().read(),
        ),
        httpClientProvider.overrideWithValue(site.client),
        colorsAtOnce,
      ],
      child: const PrEagleApp(),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> tapText(WidgetTester tester, String text) async {
  await tester.tap(find.textContaining(text).first);
  await tester.pumpAndSettle();
}

/// A file in the file tree, rather than the same text in the search.
Finder fileRow(String file) => find
    .descendant(
      of: find.byType(ListView).last,
      matching: find.textContaining(file),
    )
    .last;

/// Pulls the visible list down to refresh it.
Future<void> pullDown(WidgetTester tester, Finder list) async {
  await tester.fling(list, const Offset(0, 400), 1000);
  await tester.pumpAndSettle();
}

/// Fills in the sign-in screen and sends it.
Future<void> signIn(
  WidgetTester tester, {
  String token = FakeBitbucket.token,
}) async {
  final [email, password] = find.byType(TextField).evaluate().toList();
  await tester.enterText(find.byWidget(email.widget), FakeBitbucket.email);
  await tester.enterText(find.byWidget(password.widget), token);
  await tester.pumpAndSettle();
  await tester.ensureVisible(find.text('Sign in'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Sign in'));
  await tester.pumpAndSettle();
}
