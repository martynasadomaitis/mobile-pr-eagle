import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pr_eagle/app/widgets/change_counts.dart';
import 'package:pr_eagle/app/theme.dart';
import 'package:pr_eagle/app/widgets/action_button.dart';
import 'package:pr_eagle/app/widgets/avatar.dart';
import 'package:pr_eagle/app/widgets/markdown_text.dart';
import 'package:pr_eagle/core/models.dart';
import 'package:pr_eagle/features/review_actions/merge_screen.dart';
import 'package:pr_eagle/git_providers/demo/demo_git_provider.dart';
import 'package:pr_eagle/git_providers/git_provider.dart';
import 'package:pr_eagle/git_providers/providers.dart';

import '../support/app.dart';

const _webhooks = 'Retry failed webhooks';

/// Demo data where chosen requests fail.
class _FlakyProvider extends DemoGitProvider {
  bool failLineCounts = false;
  bool failMine = false;
  bool failBuilds = false;
  bool stoppedBuilds = false;
  bool conflicts = false;

  @override
  Future<MergeChecks> mergeChecks(PullRequestId id) async => (
    approvalsNeeded: (await super.mergeChecks(id)).approvalsNeeded,
    hasConflicts: conflicts,
    isBlocked: false,
  );

  static const _offline = GitException(GitFailure.offline);

  @override
  Future<Set<String>> conflictingFiles(PullRequestId id) async =>
      throw _offline;

  @override
  Future<LineCounts> lineCounts(PullRequestId id) async =>
      failLineCounts ? throw _offline : await super.lineCounts(id);

  @override
  Future<List<PullRequest>> pullRequests(PullRequestTab tab) async =>
      failMine && tab == PullRequestTab.mine
      ? throw _offline
      : await super.pullRequests(tab);

  @override
  Future<List<BuildResult>> builds(PullRequestId id) async => failBuilds
      ? throw _offline
      : stoppedBuilds
      ? const [BuildResult('Build', BuildState.stopped)]
      : await super.builds(id);
}

void main() {
  setUpAll(loadFonts);

  group('pull request list', () {
    testWidgets('has a tab for reviewing, own, draft and all pull requests', (
      tester,
    ) async {
      await openApp(tester);
      expect(find.text('Reviewing 7'), findsOne);
      expect(find.textContaining(_webhooks), findsOne);
      expect(find.text('billing-api #482'), findsOne);
      expect(find.text('25 min'), findsOne);
      expect(find.text('+88 −24'), findsOne);
      expect(find.text('Needs your review'), findsAtLeast(2));
      expect(find.text('Build failed'), findsOne);

      await tapText(tester, 'Mine 3');
      expect(find.textContaining(_webhooks), findsNothing);
      expect(find.text('Ready to merge'), findsAtLeast(1));
      expect(find.text('Waiting for 1 approval'), findsOne);

      await tapText(tester, 'Drafts 2');
      expect(find.text('Draft'), findsExactly(2));
      expect(find.text('Split settings page into sections'), findsOne);
    });

    testWidgets('search looks at titles, repositories, numbers and authors', (
      tester,
    ) async {
      await openApp(tester);
      await tester.tap(find.byTooltip('Search pull requests'));
      await tester.pumpAndSettle();
      for (final query in ['WEBHOOKS', 'api #482', 'rasa']) {
        await tester.enterText(find.byType(TextField), query);
        await tester.pump();
        expect(find.textContaining(_webhooks), findsOne, reason: query);
        expect(find.textContaining('VAT'), findsNothing, reason: query);
      }
      await tester.enterText(find.byType(TextField), 'nothing like this');
      await tester.pump();
      expect(find.text('No pull requests match.'), findsOne);

      // The phone's back button closes the search, not the app.
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsNothing);
      expect(find.textContaining(_webhooks), findsOne);
    });

    testWidgets('an error can be tried again', (tester) async {
      await openApp(
        tester,
        prepare: (provider) => provider.nextFailure = GitFailure.offline,
      );
      expect(find.text(GitFailure.offline.message), findsOne);
      await tapText(tester, 'Try again');
      expect(find.textContaining(_webhooks), findsOne);
    });

    testWidgets('a failed refresh keeps the list and says so', (tester) async {
      final provider = await openApp(tester);
      provider.nextFailure = GitFailure.rateLimited;
      await pullDown(tester, find.byType(ListView));
      expect(find.text(GitFailure.rateLimited.message), findsOne);
      expect(find.textContaining(_webhooks), findsOne);
    });

    testWidgets('refreshing loads missing line counts and all tabs', (
      tester,
    ) async {
      final provider = _FlakyProvider()..failLineCounts = true;
      await openApp(tester, provider: provider);
      expect(find.text('+88 −24'), findsNothing);
      provider.failLineCounts = false;
      await pullDown(tester, find.byType(ListView));
      expect(find.text('+88 −24'), findsOne);

      // Only the list of another tab fails, which is told as well.
      provider.failMine = true;
      await pullDown(tester, find.byType(ListView));
      expect(find.text(GitFailure.offline.message), findsOne);
    });

    testWidgets('a failed refresh is told after changing tabs', (tester) async {
      final provider = await openApp(tester);
      provider
        ..delay = const Duration(seconds: 1)
        ..nextFailure = GitFailure.offline;
      await tester.fling(find.byType(ListView), const Offset(0, 400), 1000);
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.textContaining('Mine'));
      await tester.pump(const Duration(seconds: 2));
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text(GitFailure.offline.message), findsOne);
      // Lets the last delayed answers arrive.
      provider.delay = Duration.zero;
      for (var i = 0; i < 3; i++) {
        await tester.pump(const Duration(seconds: 1));
      }
    });

    testWidgets('refreshing an empty list can fill it', (tester) async {
      final provider = await openApp(tester, prepare: (p) => p.isEmpty = true);
      expect(find.text('Nothing is waiting for your review.'), findsOne);
      provider.isEmpty = false;
      await pullDown(tester, find.text('Nothing is waiting for your review.'));
      expect(find.textContaining(_webhooks), findsOne);
    });
  });

  group('overview', () {
    testWidgets('shows the description, reviewers and checks', (tester) async {
      await openApp(tester);
      await tapText(tester, _webhooks);
      expect(find.textContaining('feature/webhook-retry'), findsOne);
      expect(find.text('Rasa K. opened this 25 min ago'), findsOne);
      expect(find.text('4xx responses are not retried'), findsOne);
      expect(find.text('1 of 2 approvals'), findsOne);
      expect(find.text('You'), findsOne);
      expect(find.text('Not reviewed'), findsOne);
      expect(find.text('Build #1907'), findsOne);
      expect(find.text('Merge conflicts'), findsOne);

      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(find.text('Reviewing 7'), findsOne);
    });

    testWidgets('a failed build request does not hide the rest', (
      tester,
    ) async {
      final provider = await openApp(tester);
      await tapText(tester, _webhooks);
      provider.nextFailure = GitFailure.offline;
      await pullDown(tester, find.byType(ListView));
      expect(find.text(GitFailure.offline.message), findsOne);
      expect(find.text('4xx responses are not retried'), findsOne);
    });

    testWidgets('old results are not shown as current', (tester) async {
      final provider = _FlakyProvider();
      await openApp(tester, provider: provider);
      provider.stoppedBuilds = true;
      await tapText(tester, _webhooks);
      // Loaded again since the list showed them.
      expect(find.text('Stopped'), findsOne);
      provider.failBuilds = true;
      await pullDown(tester, find.byType(ListView));
      expect(find.text('Stopped'), findsNothing);
      provider.failBuilds = false;
      await tapText(tester, 'Could not load. Try again');
      expect(find.text('Stopped'), findsOne);
    });

    testWidgets('conflicts are checked again when it opens', (tester) async {
      final provider = _FlakyProvider();
      await openApp(tester, provider: provider);
      await tapText(tester, 'Mine');
      expect(find.text('Ready to merge'), findsAtLeast(1));
      provider.conflicts = true;
      await tapText(tester, 'Cache exchange rates');
      expect(find.textContaining('Yes'), findsOne);
    });

    testWidgets('a very long title can be read in full', (tester) async {
      await openApp(tester);
      await tapText(tester, 'All open');
      final title = find.textContaining('Rename every icon');
      await tester.scrollUntilVisible(
        title,
        100,
        scrollable: find.byType(Scrollable).last,
      );
      await tapText(tester, 'Rename every icon');
      final text = tester.renderObject<RenderParagraph>(
        find.descendant(of: title, matching: find.byType(RichText)).first,
      );
      expect(text.didExceedMaxLines, isFalse);
      expect(tester.takeException(), isNull);
    });

    testWidgets('leaving during a refresh shows no error', (tester) async {
      final provider = await openApp(tester);
      await tapText(tester, _webhooks);
      provider.delay = const Duration(seconds: 1);
      await tester.fling(find.byType(ListView), const Offset(0, 400), 1000);
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();
      expect(find.text('Reviewing 7'), findsOne);
      expect(find.byType(SnackBar), findsNothing);
    });

    testWidgets('HTML is shown as typed, without comments', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: MarkdownText(
              '<p>Breaking</p>\n\nNormal\n\n<!-- fill\nthis in -->\n\nEnd',
            ),
          ),
        ),
      );
      expect(find.text('<p>Breaking</p>'), findsOne);
      expect(find.text('Normal'), findsOne);
      expect(find.text('End'), findsOne);
      expect(find.textContaining('fill'), findsNothing);
    });

    testWidgets('HTML keeps its lines, and comments in a text stay hidden', (
      tester,
    ) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: MarkdownText('<ul>\n<li>a</li>\n</ul>\n\nSee <!-- no --> it'),
          ),
        ),
      );
      expect(find.text('<ul>\n<li>a</li>\n</ul>'), findsOne);
      expect(find.text('See  it'), findsOne);
    });

    testWidgets("Bitbucket's codes for emoji are shown as emoji", (
      tester,
    ) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: MarkdownText(
              "Hi :tada: :fingers_crossed:{: data-emoji-id='1f91e' "
              "data-emoji-text='🤞' } at 10:30:45 "
              "[here](https://example.com){: data-inline-card='' } "
              '`:tada:` {a: b}',
            ),
          ),
        ),
      );
      expect(find.text('Hi 🎉 🤞 at 10:30:45 here :tada: {a: b}'), findsOne);
    });

    testWidgets('list numbers stay on one line in large text', (tester) async {
      final list = [for (var i = 1; i < 12; i++) '$i. x'].join('\n');
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(),
          home: MediaQuery(
            data: const MediaQueryData(textScaler: TextScaler.linear(2)),
            child: Scaffold(
              body: SingleChildScrollView(child: MarkdownText(list)),
            ),
          ),
        ),
      );
      expect(
        tester.getSize(find.text('10.')).height,
        tester.getSize(find.text('1.')).height,
      );
    });

    testWidgets('images are not loaded, only described', (tester) async {
      await openApp(tester);
      await tapText(tester, 'Show VAT breakdown');
      expect(
        find.textContaining('[image: Invoice with two VAT rates]'),
        findsOne,
      );
      expect(find.byType(Image), findsNothing);
    });
  });

  group('files', () {
    Future<void> openFiles(WidgetTester tester) async {
      await tapText(tester, _webhooks);
      await tapText(tester, 'Files 7');
    }

    testWidgets('folders collapse and rows are dense', (tester) async {
      await openApp(tester);
      await openFiles(tester);
      final backoff = find.text('backoff.ts'),
          deliver = find.text('deliver.ts');
      expect(find.text('test/webhooks'), findsOne);
      expect(tester.getCenter(deliver).dy - tester.getCenter(backoff).dy, 28);
      await tapText(tester, 'src');
      expect(backoff, findsNothing);
      expect(find.text('webhooks.md'), findsOne);
      await tapText(tester, 'src');
      expect(backoff, findsOne);
    });

    testWidgets('the whole tree scrolls sideways when a name is too long', (
      tester,
    ) async {
      await openApp(tester);
      await openFiles(tester);
      final tree = find.byType(ListView).last;
      final name = find.text('deliver.ts');
      final start = tester.getRect(name);
      await tester.drag(tree, const Offset(-200, 0));
      await tester.pumpAndSettle();
      expect(tester.getRect(name), start);

      // On a very narrow screen it does not fit.
      tester.view.physicalSize = const Size(220, 844);
      await tester.pumpAndSettle();
      final checkbox = tester.getRect(find.byType(Checkbox).first);
      final folder = tester.getRect(find.text('test/webhooks'));
      await tester.drag(tree, const Offset(-600, 0));
      await tester.pumpAndSettle();
      final moved = start.left - tester.getRect(name).left;
      expect(moved, greaterThan(20));
      expect(
        folder.left - tester.getRect(find.text('test/webhooks')).left,
        moved,
      );
      expect(tester.getRect(find.byType(Checkbox).first), checkbox);
      // The longest name shows up to its end, beside its line counts.
      final longest = find.text('deliver.test.ts');
      final row = find.ancestor(of: longest, matching: find.byType(InkWell));
      final counts = find.descendant(
        of: row.first,
        matching: find.byType(CommentCount),
      );
      expect(
        tester.getRect(longest).right,
        lessThan(tester.getRect(counts).left),
      );

      // Names can still be tapped, and a search starts at their start.
      await tester.enterText(find.byType(TextField), 'types');
      await tester.pumpAndSettle();
      expect(tester.getRect(fileRow('types.ts')).left, greaterThan(0));
    });

    testWidgets('the tree stays in view when its longest name goes away', (
      tester,
    ) async {
      await openApp(tester, size: const Size(260, 844));
      await openFiles(tester);
      final tree = find.byType(ListView).last;
      final place = tester.getRect(tree);
      final docs = tester.getRect(find.text('docs'));
      Future<void> scroll() async {
        await tester.drag(tree, const Offset(-600, 0));
        await tester.pumpAndSettle();
        expect(tester.getRect(find.text('docs')).left, lessThan(docs.left));
      }

      await scroll();
      // Everything that is left fits.
      await tapText(tester, 'test/webhooks');
      await tapText(tester, 'src');
      expect(tester.getRect(tree), place);
      expect(tester.getRect(find.text('docs')), docs);

      await tapText(tester, 'src');
      await tapText(tester, 'test/webhooks');
      await scroll();
      tester.view.physicalSize = const Size(844, 260);
      await tester.pump();
      expect(tester.getRect(tree).left, 0);
    });

    testWidgets('search shows a flat list with folders', (tester) async {
      await openApp(tester);
      await openFiles(tester);
      await tester.enterText(find.byType(TextField), 'types');
      await tester.pump();
      expect(find.text('types.ts  src/webhooks'), findsOne);
      expect(find.text('test/webhooks'), findsNothing);
      await tester.enterText(find.byType(TextField), 'zzz');
      await tester.pump();
      expect(find.text('No files match.'), findsOne);
    });

    testWidgets('the reviewed mark is counted and remembered', (tester) async {
      await openApp(tester);
      await openFiles(tester);
      expect(find.text('0 of 7 reviewed'), findsOne);
      await tester.tap(find.byType(Checkbox).at(1));
      await tester.pumpAndSettle();
      expect(find.text('1 of 7 reviewed'), findsOne);

      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      await openFiles(tester);
      expect(find.text('1 of 7 reviewed'), findsOne);
      expect(tester.widget<Checkbox>(find.byType(Checkbox).at(1)).value, true);
      await tester.tap(find.byType(Checkbox).at(1));
      await tester.pumpAndSettle();
      expect(find.text('0 of 7 reviewed'), findsOne);
    });
  });

  testWidgets('content keeps clear of a camera beside the screen', (
    tester,
  ) async {
    await openApp(
      tester,
      size: landscape,
      padding: const FakeViewPadding(left: 59, right: 59),
    );
    expect(tester.getTopLeft(find.byType(Avatar).first).dx, greaterThan(59));
    await tapText(tester, _webhooks);
    await tapText(tester, 'Files 7');
    expect(
      tester.getTopRight(find.byType(Checkbox).first).dx,
      lessThanOrEqualTo(844 - 59),
    );
  });

  testWidgets('a mark that cannot be saved is told', (tester) async {
    await openApp(tester);
    await tapText(tester, _webhooks);
    await tapText(tester, 'Files 7');
    storage.isFull = true;
    await tester.tap(find.byType(Checkbox).first);
    await tester.pumpAndSettle();
    expect(find.text('0 of 7 reviewed'), findsOne);
    expect(find.textContaining('could not be saved'), findsOne);
  });

  testWidgets('unreadable marks are told and can be loaded again', (
    tester,
  ) async {
    await openApp(tester);
    storage.isBroken = true;
    await tapText(tester, _webhooks);
    await tapText(tester, 'Files 7');
    expect(find.text('Marks not loaded'), findsOne);
    storage.isBroken = false;
    await pullDown(tester, find.byType(ListView));
    expect(find.text('0 of 7 reviewed'), findsOne);
  });

  testWidgets('leaving the files closes the keyboard of the search', (
    tester,
  ) async {
    await openApp(tester);
    await tapText(tester, 'Retry failed webhooks');
    await tapText(tester, 'Files 7');
    await tester.showKeyboard(find.byType(TextField));
    expect(tester.testTextInput.isVisible, isTrue);
    await tapText(tester, 'Overview');
    expect(tester.testTextInput.isVisible, isFalse);

    // Opening a file does the same, also after coming back.
    await tapText(tester, 'Files 7');
    await tester.showKeyboard(find.byType(TextField));
    await tapText(tester, 'deliver.ts');
    expect(tester.testTextInput.isVisible, isFalse);
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(tester.testTextInput.isVisible, isFalse);
  });

  testWidgets('searching files sideways leaves room for matches', (
    tester,
  ) async {
    await openApp(tester, size: const Size(568, 320));
    await tapText(tester, _webhooks);
    await tapText(tester, 'Files 7');
    await tester.showKeyboard(find.byType(TextField));
    tester.view.viewInsets = const FakeViewPadding(bottom: 190);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'webhooks');
    await tester.pumpAndSettle();
    final search = tester.getRect(find.byType(TextField));
    expect(search.top, greaterThanOrEqualTo(0));
    expect(320 - 190 - search.bottom, greaterThan(56));
    expect(tester.getTopLeft(fileRow('webhooks.md')).dy, lessThan(130));
  });

  group('every demo pull request fits', () {
    for (final (name, size, textScale) in [
      ('in portrait', portrait, 1.0),
      ('in landscape', landscape, 1.0),
      ('on a small phone with large text', const Size(320, 568), 2.0),
    ]) {
      testWidgets(name, (tester) async {
        final provider = await openApp(
          tester,
          size: size,
          textScale: textScale,
        );
        final all = await provider.pullRequests(PullRequestTab.all);
        await tester.dragUntilVisible(
          find.textContaining('All open'),
          find.textContaining('Reviewing'),
          const Offset(-50, 0),
        );
        await tapText(tester, 'All open');
        // Anything that does not fit fails the test by itself.
        for (final pullRequest in all) {
          final title = find.text(pullRequest.title);
          await tester.scrollUntilVisible(
            title,
            100,
            scrollable: find
                .descendant(
                  of: find.byType(RefreshIndicator),
                  matching: find.byType(Scrollable),
                )
                .first,
          );
          await tester.pumpAndSettle();
          await tester.tap(title);
          await tester.pumpAndSettle();
          for (var i = 0; i < 3; i++) {
            await tester.drag(find.byType(ListView), const Offset(0, -300));
            await tester.pumpAndSettle();
          }
          // Brings the toolbar back.
          await tester.drag(find.byType(ListView), const Offset(0, 120));
          await tester.pumpAndSettle();
          await tapText(tester, 'Files');
          for (var i = 0; i < 3; i++) {
            await tester.drag(find.byType(ListView), const Offset(0, -300));
            await tester.pumpAndSettle();
          }
          await tester.drag(find.byType(ListView), const Offset(0, 120));
          await tester.pumpAndSettle();
          await tester.tap(find.byTooltip('Back'));
          await tester.pumpAndSettle();
        }
      });
    }
  });

  group('merge conflicts', () {
    Future<void> openIcons(
      WidgetTester tester, {
      DemoGitProvider? provider,
    }) async {
      await openApp(tester, provider: provider);
      final title = find.textContaining('Rename every icon');
      await tester.dragUntilVisible(
        title,
        find.byType(ListView),
        const Offset(0, -200),
      );
      await tester.pumpAndSettle();
      await tapText(tester, 'Rename every icon');
      await tester.drag(find.byType(ListView), const Offset(0, -600));
      await tester.pumpAndSettle();
    }

    ActionButton button(WidgetTester tester, String text) =>
        tester.widget(find.widgetWithText(ActionButton, text));

    testWidgets('show at their files', (tester) async {
      final semantics = tester.ensureSemantics();
      await openIcons(tester);
      expect(find.text('In 3 files'), findsOne);
      await tapText(tester, 'Files');
      final file = find.bySemanticsLabel(
        RegExp('Merge conflict, modified.*names.min.json', dotAll: true),
      );
      expect(file, findsOne);
      expect(find.text('C'), findsOne);
      // A closed folder has the mark of its files.
      Future<void> toggleIcons() async {
        await tester.tap(find.text('icons').first);
        await tester.pumpAndSettle();
      }

      await toggleIcons();
      expect(file, findsNothing);
      expect(find.text('C'), findsOne);
      await toggleIcons();
      // Bitbucket may know a renamed file by its old name.
      for (final name in ['Icon.tsx', 'Icon12.tsx']) {
        await tester.enterText(find.byType(TextField), name);
        await tester.pumpAndSettle();
        expect(find.text('C'), findsOne, reason: name);
      }
      semantics.dispose();
    });

    testWidgets('stop the merge buttons', (tester) async {
      await openIcons(tester);
      expect(button(tester, 'Merge').onPressed, isNull);
      expect(button(tester, 'Approve').onPressed, isNotNull);
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();

      // One that turns up while the user is about to merge.
      final provider = _FlakyProvider();
      await openApp(tester, provider: provider);
      await tapText(tester, _webhooks);
      expect(button(tester, 'Merge').onPressed, isNotNull);
      await tester.tap(find.text('Merge'));
      await tester.pumpAndSettle();
      expect(button(tester, 'Merge into main').onPressed, isNotNull);
      provider.conflicts = true;
      ProviderScope.containerOf(
        tester.element(find.byType(MergeScreen)),
      ).invalidate(mergeChecksProvider);
      await tester.pumpAndSettle();
      expect(find.text('Merge conflicts'), findsOne);
      expect(button(tester, 'Merge into main').onPressed, isNull);
    });

    testWidgets('still show when their files do not load', (tester) async {
      await openIcons(tester, provider: _FlakyProvider()..conflicts = true);
      expect(find.text('Yes, files unknown'), findsOne);
      await tapText(tester, 'Files');
      expect(find.text('assets'), findsOne);
      expect(tester.takeException(), isNull);
    });
  });

  testWidgets('a folder marks everything in it as reviewed', (tester) async {
    await openApp(tester);
    await tapText(tester, _webhooks);
    await tapText(tester, 'Files');
    bool? isReviewed(String name) => tester
        .widget<Checkbox>(
          find.byWidgetPredicate(
            (it) => it is Checkbox && it.semanticLabel == 'Reviewed $name',
          ),
        )
        .value;
    Future<void> tap(String name) async {
      await tester.tap(
        find.byWidgetPredicate(
          (it) => it is Checkbox && it.semanticLabel == 'Reviewed $name',
        ),
      );
      await tester.pumpAndSettle();
    }

    expect(isReviewed('all files in src'), isFalse);
    await tap('types.ts');
    // Only some of its files.
    expect(isReviewed('all files in src'), isNull);
    expect(isReviewed('all files in config'), isFalse);

    await tap('all files in src');
    expect(find.text('5 files marked as reviewed.'), findsOne);
    expect(find.text('5 of 7 reviewed'), findsOne);
    for (final name in ['all files in webhooks', 'all files in config']) {
      expect(isReviewed(name), isTrue);
    }
    expect(isReviewed('webhooks.md'), isFalse);

    // Undo gives back what was there, also after leaving.
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    await tapText(tester, 'Undo');
    await tapText(tester, _webhooks);
    await tapText(tester, 'Files');
    expect(find.text('1 of 7 reviewed'), findsOne);
    expect(isReviewed('types.ts'), isTrue);

    await tap('all files in webhooks');
    await tap('all files in webhooks');
    expect(find.text('4 files marked as not reviewed.'), findsOne);
    expect(find.text('0 of 7 reviewed'), findsOne);

    // The message waits for the one with Undo.
    storage.isFull = true;
    await tap('all files in src');
    await tester.pump(const Duration(seconds: 6));
    await tester.pumpAndSettle();
    expect(find.textContaining('could not be saved'), findsOne);
    expect(isReviewed('all files in src'), isFalse);
  });

  testWidgets('the toolbar and the file search hide while scrolling down', (
    tester,
  ) async {
    await openApp(tester);
    await tapText(tester, 'All open');
    await tester.scrollUntilVisible(
      find.textContaining('Rename every icon'),
      100,
      scrollable: find.byType(Scrollable).last,
    );
    await tapText(tester, 'Rename every icon');
    double top(String text) => tester.getTopLeft(find.text(text)).dy;
    Future<void> drag(double by) async {
      await tester.drag(find.byType(ListView), Offset(0, by));
      await tester.pumpAndSettle();
    }

    await tapText(tester, 'Files');
    final search = find.byType(TextField);
    final shown = (top('Overview'), tester.getTopLeft(search).dy);
    await drag(-400);
    expect(top('Overview'), lessThan(0));
    expect(tester.getBottomLeft(search).dy, lessThan(0));
    // A finger that moves back a little brings nothing back.
    await drag(60);
    expect(top('Overview'), lessThan(0));
    await drag(60);
    expect((top('Overview'), tester.getTopLeft(search).dy), shown);

    // Changing the search starts at the first match, with the bars.
    await tester.showKeyboard(search);
    await drag(-400);
    expect(top('Overview'), lessThan(0));
    await tester.enterText(search, 's');
    await tester.pumpAndSettle();
    expect((top('Overview'), tester.getTopLeft(search).dy), shown);
  });

  testWidgets('the toolbar hides while scrolling down the overview', (
    tester,
  ) async {
    await openApp(tester, size: const Size(320, 500));
    await tapText(tester, _webhooks);
    double top() => tester.getTopLeft(find.text('Files 7')).dy;
    final shown = top();
    await tester.drag(find.byType(ListView), const Offset(0, -150));
    await tester.pumpAndSettle();
    expect(top(), lessThan(0));
    // Moving back and forth a little changes nothing, in either direction.
    for (final by in [50.0, -50.0, 50.0, -50.0]) {
      await tester.drag(find.byType(ListView), Offset(0, by));
      await tester.pumpAndSettle();
      expect(top(), lessThan(0));
    }
    await tester.drag(find.byType(ListView), const Offset(0, 100));
    await tester.pumpAndSettle();
    expect(top(), shown);
    for (final by in [-40.0, 40.0, -40.0, 40.0]) {
      await tester.drag(find.byType(ListView), Offset(0, by));
      await tester.pumpAndSettle();
      expect(top(), shown);
    }
  });

  testWidgets('the toolbar returns when a list gets short', (tester) async {
    await openApp(tester);
    await tapText(tester, 'All open');
    await tester.scrollUntilVisible(
      find.textContaining('Rename every icon'),
      100,
      scrollable: find.byType(Scrollable).last,
    );
    await tapText(tester, 'Rename every icon');
    await tapText(tester, 'Files');
    setScreen(tester, size: const Size(320, 322));
    await tester.pumpAndSettle();
    // The bars stay until the files reach the top.
    await tester.drag(find.byType(ListView), const Offset(0, -100));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.text('Overview')).dy, greaterThan(0));
    await tester.drag(find.byType(ListView), const Offset(0, -110));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.text('Overview')).dy, lessThan(0));
    await tester.tap(find.text('src'));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.text('Overview')).dy, greaterThan(0));
    expect(tester.takeException(), isNull);
  });

  testWidgets('demo options can empty the list', (tester) async {
    await openApp(tester);
    await tester.tap(find.byTooltip('Demo options'));
    await tester.pumpAndSettle();
    await tapText(tester, 'No pull requests');
    await tester.tapAt(const Offset(200, 20));
    await tester.pumpAndSettle();
    expect(find.text('Reviewing 0'), findsOne);
  });
}
