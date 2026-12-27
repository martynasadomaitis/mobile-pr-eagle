import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pr_eagle/features/pull_request_list/pull_request_list_screen.dart';
import 'package:pr_eagle/git_providers/providers.dart';

import '../../support/app.dart';

void main() {
  /// The tab that shows.
  String selected(WidgetTester tester) => tester
      .widgetList<Semantics>(
        find.descendant(
          of: find.byType(PullRequestListScreen),
          matching: find.byWidgetPredicate(
            (it) => it is Semantics && it.properties.selected == true,
          ),
        ),
      )
      .map(
        (it) => tester
            .widget<Text>(
              find.descendant(
                of: find.byWidget(it),
                matching: find.byType(Text),
              ),
            )
            .data!,
      )
      .single;

  Future<void> choose(WidgetTester tester, String tab) async {
    // The last one is partly beside a narrow screen.
    await tester.ensureVisible(find.textContaining(tab));
    await tester.pumpAndSettle();
    await tapText(tester, tab);
  }

  testWidgets('the app opens at the tab that showed last', (tester) async {
    await openApp(tester);
    expect(selected(tester), startsWith('Reviewing'));
    await choose(tester, 'All open');
    expect(selected(tester), startsWith('All open'));

    await openApp(tester, isRestart: true);
    expect(selected(tester), startsWith('All open'));
    await choose(tester, 'Mine');
    await openApp(tester, isRestart: true);
    expect(selected(tester), startsWith('Mine'));
  });

  testWidgets('the tab that shows is in sight, also in large text', (
    tester,
  ) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await openApp(tester);
    await choose(tester, 'All open');
    await openApp(tester, isRestart: true);
    final pill = tester.getRect(find.textContaining('All open'));
    expect(pill.left, greaterThanOrEqualTo(0));
    expect(pill.right, lessThanOrEqualTo(portrait.width));
  });

  testWidgets('the tabs stay where the user scrolled them', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await openApp(tester);
    final reviewing = find.textContaining('Reviewing');
    final start = tester.getRect(reviewing).left;
    // It is in sight already.
    await tapText(tester, 'Mine');
    expect(tester.getRect(reviewing).left, start);

    // Now the chosen one leaves the screen.
    await tapText(tester, 'Reviewing');
    await tester.drag(reviewing, const Offset(-150, 0));
    await tester.pumpAndSettle();
    final scrolled = tester.getRect(reviewing).left;
    expect(scrolled, lessThan(start - 50));
    ProviderScope.containerOf(
      tester.element(reviewing),
    ).invalidate(pullRequestsProvider);
    await tester.pumpAndSettle();
    expect(tester.getRect(reviewing).left, scrolled);
  });

  testWidgets('a phone that cannot store anything is fine', (tester) async {
    await openApp(tester);
    storage
      ..isFull = true
      ..isBroken = true;
    await choose(tester, 'Mine');
    expect(selected(tester), startsWith('Mine'));
    await openApp(tester, isRestart: true);
    expect(selected(tester), startsWith('Reviewing'));
    expect(tester.takeException(), isNull);
  });
}
