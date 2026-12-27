import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pr_eagle/app/stored_choice.dart';
import 'package:pr_eagle/app/theme.dart';
import 'package:pr_eagle/features/code_viewer/code_colors.dart';
import 'package:pr_eagle/features/code_viewer/code_line_painter.dart';
import 'package:pr_eagle/features/settings/settings_screen.dart';

import '../../support/app.dart';

void main() {
  Brightness shown(WidgetTester tester) =>
      Theme.of(tester.element(find.byType(Scaffold).last)).brightness;

  Future<void> openSettings(WidgetTester tester) async {
    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
  }

  void setPhone(WidgetTester tester, Brightness brightness) {
    tester.platformDispatcher.platformBrightnessTestValue = brightness;
    addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
  }

  testWidgets('starts with the theme of the phone and follows it', (
    tester,
  ) async {
    await openApp(tester);
    expect(shown(tester), Brightness.light);
    setPhone(tester, Brightness.dark);
    await tester.pumpAndSettle();
    expect(shown(tester), Brightness.dark);
    await openSettings(tester);
    expect(
      tester.widget<RadioGroup<ThemeMode>>(find.byType(RadioGroup<ThemeMode>)),
      isA<RadioGroup<ThemeMode>>().having(
        (it) => it.groupValue,
        'choice',
        ThemeMode.system,
      ),
    );
  });

  testWidgets('a chosen theme applies at once and is remembered', (
    tester,
  ) async {
    await openApp(tester);
    await openSettings(tester);
    await tester.tap(find.text('Dark'));
    // Without waiting for an animation.
    await tester.pump();
    expect(shown(tester), Brightness.dark);
    expect(
      tester.widget<Scaffold>(find.byType(Scaffold).last).backgroundColor,
      AppColors.dark.surface,
    );
    expect((await readStoredChoices())['theme'], 'dark');

    // The phone no longer matters.
    await tapText(tester, 'Light');
    setPhone(tester, Brightness.dark);
    await tester.pumpAndSettle();
    expect(shown(tester), Brightness.light);
    expect((await readStoredChoices())['theme'], 'light');
    await openApp(tester, isRestart: true);
    expect(shown(tester), Brightness.light);
    await openSettings(tester);
    await tapText(tester, 'Same as the phone');
    expect(shown(tester), Brightness.dark);
  });

  testWidgets('a theme that cannot be stored lasts until the app closes', (
    tester,
  ) async {
    await openApp(tester);
    storage.isFull = true;
    await openSettings(tester);
    await tapText(tester, 'Dark');
    expect(shown(tester), Brightness.dark);
    expect(tester.takeException(), isNull);
    expect(await readStoredChoices(), isEmpty);
    storage.isBroken = true;
    expect(await readStoredChoices(), isEmpty);
  });

  testWidgets('open code changes its colours with the phone', (tester) async {
    await openApp(tester);
    await tapText(tester, 'Retry failed webhooks');
    await tapText(tester, 'Files 7');
    await tapText(tester, 'deliver.ts');
    Iterable<CodeColors> painted() => tester
        .widgetList<CustomPaint>(find.byType(CustomPaint))
        .map((it) => it.painter)
        .whereType<CodeRowPainter>()
        .map((it) => it.cache.colors);
    expect(painted(), isNotEmpty);
    expect(painted(), everyElement(CodeColors.light));
    setPhone(tester, Brightness.dark);
    await tester.pumpAndSettle();
    expect(painted(), everyElement(CodeColors.dark));
    expect(tester.takeException(), isNull);
  });

  testWidgets('shows the licences of what the app uses', (tester) async {
    await openApp(tester);
    await openSettings(tester);
    await tapText(tester, 'Open-source licenses');
    expect(find.byType(LicensePage), findsOne);
    expect(tester.takeException(), isNull);
  });

  testWidgets('fits a small phone with large text', (tester) async {
    await openApp(tester, size: const Size(320, 480), textScale: 2);
    await openSettings(tester);
    expect(find.byType(SettingsScreen), findsOne);
    expect(tester.takeException(), isNull);
  });
}
