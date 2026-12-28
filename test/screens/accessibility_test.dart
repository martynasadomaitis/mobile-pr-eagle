import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pr_eagle/features/code_viewer/code_view.dart';

import '../support/app.dart';
import '../support/fake_bitbucket.dart';

/// Smaller than the 48 that Android recommends, because the user asked for
/// dense screens.
const _smallestTarget = MinimumTapTargetGuideline(size: Size(28, 28), link: '');

/// The colours have their own test, because Flutter's check of the contrast
/// also reports black letters when they are thin.
void main() {
  setUpAll(loadFonts);

  Future<void> check(WidgetTester tester, {bool checksSize = true}) async {
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    if (checksSize) await expectLater(tester, meetsGuideline(_smallestTarget));
  }

  Future<void> tapTip(WidgetTester tester, String tip) async {
    await tester.tap(find.byTooltip(tip));
    await tester.pumpAndSettle();
  }

  for (final (name, size) in [
    ('portrait', portrait),
    ('landscape', landscape),
  ]) {
    testWidgets('every button has a name and room in $name', (tester) async {
      final semantics = tester.ensureSemantics();
      await openApp(tester, size: size);
      await check(tester);
      await tapTip(tester, 'Search pull requests');
      await check(tester);
      await tapTip(tester, 'Close search');
      await tapTip(tester, 'Settings');
      await check(tester);
      await tapTip(tester, 'Back');
      await tapText(tester, 'Retry failed webhooks');
      await check(tester);
      await tapTip(tester, 'Edit title and description');
      await check(tester);
      await tapTip(tester, 'Back');
      await tapText(tester, 'Decline');
      await check(tester);
      await tapText(tester, 'Keep it open');
      await tester.tap(find.text('Merge'));
      await tester.pumpAndSettle();
      await check(tester);
      await tapTip(tester, 'Back');
      await tapText(tester, 'Comments 5');
      await check(tester);
      await tester.tap(find.byTooltip('Resolve').first);
      await tester.pumpAndSettle();
      await check(tester);
      await tester.tap(find.textContaining('Jonas L.: This also waits'));
      await tester.pumpAndSettle();
      await check(tester);
      await tapText(tester, 'Files 7');
      await check(tester);
      await tapText(tester, 'deliver.ts');
      await check(tester);
      await tapText(tester, 'Full file');
      await check(tester);
      semantics.dispose();
    });

    testWidgets('so do those for signing in in $name', (tester) async {
      final semantics = tester.ensureSemantics();
      await openBitbucket(tester, FakeBitbucket(), size: size);
      // The permissions are only text that can be copied.
      await check(tester, checksSize: false);
      await tester.tap(find.text('GitHub'));
      await tester.pumpAndSettle();
      await check(tester, checksSize: false);
      await tester.tap(find.text('Bitbucket'));
      await tester.pumpAndSettle();
      await signIn(tester);
      await tapText(tester, 'billing-web');
      await check(tester);
      await tapText(tester, 'Follow 1');
      await tester.tap(find.byTooltip(RegExp('^Account')));
      await tester.pumpAndSettle();
      await check(tester);
      await tester.ensureVisible(find.text('Add an account'));
      await tapText(tester, 'Add an account');
      await check(tester, checksSize: false);
      await signIn(
        tester,
        email: FakeBitbucket.otherEmail,
        token: FakeBitbucket.otherToken,
      );
      await tapText(tester, 'billing-web');
      await tapText(tester, 'Follow 1');
      await tester.tap(find.byTooltip(RegExp('^Account')));
      await tester.pumpAndSettle();
      await check(tester);
      semantics.dispose();
    });
  }

  testWidgets('the bars stay for a screen reader', (tester) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(accessibleNavigation: true);
    await openApp(tester);
    await tapText(tester, 'All open');
    await tapText(tester, 'Lock ledger rows');
    await tapText(tester, 'Files 2');
    await tapText(tester, 'lock.ts');
    double top() => tester.getTopLeft(find.byTooltip('Next change')).dy;
    final shown = top();
    await tester.drag(find.byType(CodeView), const Offset(0, -900));
    await tester.pumpAndSettle();
    expect(top(), shown);
  });

  testWidgets('screens have headings', (tester) async {
    final semantics = tester.ensureSemantics();
    await openApp(tester);
    Matcher heading(String label) => isSemantics(isHeader: true, label: label);
    expect(
      tester.getSemantics(find.text('Pull requests')),
      heading('Pull requests'),
    );
    await tapTip(tester, 'Settings');
    expect(tester.getSemantics(find.text('Settings')), heading('Settings'));
    semantics.dispose();
  });
}
