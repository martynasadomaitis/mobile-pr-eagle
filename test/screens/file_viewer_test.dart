import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pr_eagle/app/router.dart';
import 'package:pr_eagle/core/models.dart';
import 'package:pr_eagle/features/code_viewer/code_document.dart';
import 'package:pr_eagle/features/code_viewer/code_toolbar.dart';
import 'package:pr_eagle/features/code_viewer/code_view.dart';
import 'package:pr_eagle/features/code_viewer/file_viewer_screen.dart';
import 'package:pr_eagle/features/code_viewer/gap_row.dart';
import 'package:pr_eagle/git_providers/demo/demo_git_provider.dart';
import 'package:pr_eagle/git_providers/git_provider.dart';

import '../support/app.dart';

/// Gives other answers than the demo data for as long as they are set.
class _ChangingProvider extends DemoGitProvider {
  _ChangingProvider({this.diff, this.content, this.contentFailure});

  String? diff;
  String? content;
  GitFailure? contentFailure;
  Duration contentDelay = Duration.zero;

  /// The latest commit, which changes every file.
  String? commit;

  /// The commit of every diff that was asked for.
  final diffsAt = <String>[];
  int contentRequests = 0;

  @override
  Future<PullRequest> pullRequest(PullRequestId id) async {
    final real = await super.pullRequest(id);
    return PullRequest(
      id: id,
      title: real.title,
      author: real.author,
      createdOn: real.createdOn,
      sourceBranch: real.sourceBranch,
      destinationBranch: real.destinationBranch,
      commit: commit ?? real.commit,
    );
  }

  @override
  Future<List<ChangedFile>> changedFiles(Revision revision) async => [
    for (final file in await super.changedFiles(revision))
      ChangedFile(
        path: file.path,
        oldPath: file.oldPath,
        change: file.change,
        lines: file.lines,
        fingerprint: '${file.fingerprint} ${commit ?? ''}',
      ),
  ];

  @override
  Future<String> fileDiff(Revision revision, ChangedFile file) async {
    diffsAt.add(revision.commit);
    return diff ?? await super.fileDiff(revision, file);
  }

  @override
  Future<String> fileContent(Revision revision, ChangedFile file) async {
    contentRequests++;
    if (contentDelay > Duration.zero) await Future<void>.delayed(contentDelay);
    if (contentFailure case final failure?) throw GitException(failure);
    return content ?? await super.fileContent(revision, file);
  }
}

void main() {
  setUpAll(loadFonts);

  /// Opens a file from the files of a pull request.
  Future<DemoGitProvider> openFile(
    WidgetTester tester,
    String file, {
    String pullRequest = 'Retry failed webhooks',
    Size size = portrait,
    double textScale = 1,
    DemoGitProvider? provider,
    void Function(DemoGitProvider provider)? prepare,
    void Function(DemoGitProvider provider)? beforeOpening,
  }) async {
    provider = await openApp(
      tester,
      size: size,
      textScale: textScale,
      provider: provider,
      prepare: prepare,
    );
    await tester.dragUntilVisible(
      find.textContaining(pullRequest),
      find.byType(ListView),
      const Offset(0, -200),
    );
    await tester.pumpAndSettle();
    await tapText(tester, pullRequest);
    await tapText(tester, 'Files');
    await tester.enterText(find.byType(TextField), file);
    await tester.pumpAndSettle();
    beforeOpening?.call(provider);
    await tester.tap(fileRow(file));
    await tester.pumpAndSettle();
    expect(find.byType(FileViewerScreen), findsOne);
    return provider;
  }

  CodeView code(WidgetTester tester) => tester.widget(find.byType(CodeView));

  List<int?> numbers(Iterable<CodeLine?> lines) => [
    for (final line in lines) line?.number,
  ];

  Future<void> turnTo(WidgetTester tester, Size size) async {
    tester.view.physicalSize = size;
    await tester.pumpAndSettle();
  }

  testWidgets('shows the diff, and opens unchanged lines', (tester) async {
    await openFile(tester, 'deliver.ts');
    expect(code(tester).oldLines, isNull);
    expect(code(tester).lines, hasLength(27));
    expect(code(tester).lines[2]!.spans, isNotEmpty);

    await tapText(tester, 'Show 10 unchanged lines');
    expect(code(tester).lines, hasLength(37));
    expect(code(tester).lines.last!.number, 34);
    await tester.drag(find.byType(CodeView), const Offset(0, -300));
    await tester.pumpAndSettle();
    await tapText(tester, 'Hide 10 unchanged lines');
    expect(code(tester).lines, hasLength(27));
  });

  testWidgets('opens long unchanged parts step by step, in place', (
    tester,
  ) async {
    await openFile(tester, 'lock.ts', pullRequest: 'Lock ledger rows');
    final before = code(tester).lines.length;
    final first = code(tester).lines.first!.number!;
    expect(first, greaterThan(100));
    // At the start of the file, lines can only be added above the code.
    final up = find.byTooltip('Show 20 more lines above the code below');
    await tester.tap(up.first);
    await tester.pumpAndSettle();
    expect(code(tester).lines, hasLength(before + 20));
    expect(code(tester).lines.first!.number, first - 20);
  });

  testWidgets('shows the full file at the same place', (tester) async {
    await openFile(tester, 'lock.ts', pullRequest: 'Lock ledger rows');
    CodeViewState view() => tester.state(find.byType(CodeView));
    // Just below the toolbar.
    int? top() => code(
      tester,
    ).lines[view().positionAt(const Offset(100, 81)).line]!.number;
    await tester.drag(find.byType(CodeView), const Offset(0, -1560));
    await tester.pumpAndSettle();
    // Brings the toolbar back.
    await tester.drag(find.byType(CodeView), const Offset(0, 120));
    await tester.pumpAndSettle();
    final before = top();

    await tapText(tester, 'Full file');
    expect(code(tester).lines.length, greaterThan(5000));
    expect(code(tester).tintChanges, isFalse);
    expect(top(), closeTo(before!, 2));
    await tapText(tester, 'Diff');
    expect(top(), closeTo(before, 2));
  });

  testWidgets('turning the phone shows old and new side by side', (
    tester,
  ) async {
    await openFile(tester, 'deliver.ts');
    await turnTo(tester, landscape);
    expect(numbers(code(tester).oldLines!).take(5), [1, null, null, 2, 3]);
    expect(numbers(code(tester).lines).take(5), [1, 2, 3, 4, 5]);

    await tapText(tester, 'Full file');
    expect(code(tester).tintChanges, isFalse);
    // The same view in both positions.
    await turnTo(tester, portrait);
    expect(code(tester).tintChanges, isFalse);
    await tapText(tester, 'Diff');
    await turnTo(tester, landscape);
    expect(code(tester).oldLines, isNotNull);

    // The choice between the two diffs is remembered.
    await tapText(tester, 'Unified');
    expect(code(tester).oldLines, isNull);
    await turnTo(tester, portrait);
    await turnTo(tester, landscape);
    expect(code(tester).oldLines, isNull);
    await tester.tap(find.byTooltip('Next file'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Next file'));
    await tester.pumpAndSettle();
    expect(code(tester).oldLines, isNull);
    await tapText(tester, 'Side by side');
    expect(code(tester).oldLines, isNotNull);
  });

  testWidgets('a button turns the screen, until the viewer closes', (
    tester,
  ) async {
    final asked = <Object?>[];
    var bars = 2;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'SystemChrome.setPreferredOrientations') {
          asked.add(call.arguments);
        } else if (call.method == 'SystemChrome.setEnabledSystemUIOverlays') {
          bars = (call.arguments as List).length;
        }
        return null;
      },
    );
    await openFile(tester, 'deliver.ts');
    await tester.tap(find.byTooltip('Turn to landscape'));
    expect(asked.removeLast(), [
      'DeviceOrientation.landscapeLeft',
      'DeviceOrientation.landscapeRight',
    ]);
    await turnTo(tester, landscape);
    // The status bar makes room for code.
    expect(bars, 1);
    await tester.tap(find.byTooltip('Turn to portrait'));
    expect(asked.removeLast(), ['DeviceOrientation.portraitUp']);
    await turnTo(tester, portrait);
    expect(bars, 2);
    await turnTo(tester, landscape);
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(asked.removeLast(), isEmpty);
    expect(find.byType(FileViewerScreen), findsNothing);
    // The pull request leaves it out too, but not the list of them.
    expect(bars, 1);
    await turnTo(tester, portrait);
    expect(bars, 2);
    await turnTo(tester, landscape);
    expect(bars, 1);
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(bars, 2);
  });

  testWidgets('a button shows all unchanged lines, in every file', (
    tester,
  ) async {
    await openFile(tester, 'deliver.ts');
    await tapText(tester, 'Show 10 unchanged lines');
    await tester.tap(find.byTooltip('Show all unchanged lines'));
    await tester.pumpAndSettle();
    expect(code(tester).lines, hasLength(37));
    expect(find.byType(GapRow, skipOffstage: false), findsNothing);

    // The deleted file in between has no such lines.
    await tester.tap(find.byTooltip('Next file'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Hide unchanged lines'), findsNothing);
    await tester.tap(find.byTooltip('Next file'));
    await tester.pumpAndSettle();
    expect(find.textContaining('unchanged line'), findsNothing);
    expect(code(tester).lines.first!.number, 1);
    await turnTo(tester, landscape);
    expect(code(tester).oldLines!.first!.number, 1);
    expect(find.byType(GapRow, skipOffstage: false), findsNothing);
    // The full file always has them all.
    await tapText(tester, 'Full file');
    expect(find.byTooltip('Hide unchanged lines'), findsNothing);
    await turnTo(tester, portrait);

    // Also after going back to the tree.
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'deliver.ts');
    await tester.pumpAndSettle();
    await tester.tap(fileRow('deliver.ts'));
    await tester.pumpAndSettle();
    expect(code(tester).lines, hasLength(37));
    // That includes lines that were opened by hand before.
    await tester.tap(find.byTooltip('Hide unchanged lines'));
    await tester.pumpAndSettle();
    expect(code(tester).lines, hasLength(27));
    expect(find.text('Show 10 unchanged lines'), findsOne);
  });

  testWidgets('all unchanged lines show at once when the file has loaded', (
    tester,
  ) async {
    final provider = _ChangingProvider();
    await openFile(tester, 'deliver.ts', provider: provider);
    await tester.tap(find.byTooltip('Show all unchanged lines'));
    await tester.pumpAndSettle();

    // Over the deleted file to the next one.
    provider.contentDelay = const Duration(seconds: 5);
    await tester.tap(find.byTooltip('Next file'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Next file'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(CodeView), findsNothing);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(find.byType(GapRow, skipOffstage: false), findsNothing);
    expect(code(tester).lines.first!.number, 1);

    // Without the file, the diff still shows, with a way to try again.
    provider
      ..contentDelay = Duration.zero
      ..contentFailure = GitFailure.offline;
    await tester.tap(find.byTooltip('Next file'));
    await tester.pumpAndSettle();
    expect(find.textContaining('unchanged line'), findsAtLeast(1));
    provider.contentFailure = null;
    await tapText(tester, 'unchanged line');
    expect(find.textContaining('unchanged line'), findsNothing);
  });

  testWidgets('showing all lines keeps the place in the file', (tester) async {
    await openFile(tester, 'lock.ts', pullRequest: 'Lock ledger rows');
    CodeViewState view() => tester.state(find.byType(CodeView));
    int? top() => code(
      tester,
    ).lines[view().positionAt(const Offset(100, 81)).line]!.number;
    await tester.drag(find.byType(CodeView), const Offset(0, -900));
    await tester.pumpAndSettle();
    await tester.drag(find.byType(CodeView), const Offset(0, 120));
    await tester.pumpAndSettle();
    final before = top();
    await tester.tap(find.byTooltip('Show all unchanged lines'));
    await tester.pumpAndSettle();
    expect(code(tester).lines.length, greaterThan(5000));
    expect(top(), before);
    await tester.tap(find.byTooltip('Hide unchanged lines'));
    await tester.pumpAndSettle();
    expect(top(), before);
  });

  testWidgets('says when all lines cannot be shown, and tries again', (
    tester,
  ) async {
    final provider = _ChangingProvider(contentFailure: GitFailure.offline);
    await openFile(tester, 'deliver.ts', provider: provider);
    await tester.tap(find.byTooltip('Show all unchanged lines'));
    await tester.pumpAndSettle();
    expect(find.textContaining('No connection'), findsOne);
    await tester.tap(find.byTooltip('Hide unchanged lines'));
    await tester.pumpAndSettle();
    provider.contentFailure = null;
    await tester.tap(find.byTooltip('Show all unchanged lines'));
    await tester.pumpAndSettle();
    expect(code(tester).lines, hasLength(37));
  });

  testWidgets('a rename has no unchanged lines to show', (tester) async {
    await openFile(tester, 'trash.svg', pullRequest: 'Rename every icon');
    expect(find.byTooltip('Show all unchanged lines'), findsNothing);
  });

  testWidgets('the zoom stays the same in every file', (tester) async {
    await openFile(tester, 'webhooks.ts');
    double zoom() => tester.state<CodeViewState>(find.byType(CodeView)).zoom;
    Future<void> openAgain() async {
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      await tester.tap(fileRow('webhooks.ts'));
      await tester.pumpAndSettle();
    }

    final a = await tester.startGesture(const Offset(200, 300));
    final b = await tester.startGesture(const Offset(200, 400), pointer: 9);
    await b.moveBy(const Offset(0, 50));
    await a.up();
    await b.up();
    await tester.pumpAndSettle();
    final chosen = zoom();
    expect(chosen, closeTo(1.5, 0.1));
    await tester.tap(find.byTooltip('Next file'));
    await tester.pumpAndSettle();
    expect(zoom(), chosen);
    await openAgain();
    expect(zoom(), chosen);

    await tester.tap(find.byTooltip('Reset zoom'));
    await tester.pumpAndSettle();
    await openAgain();
    expect(zoom(), 1);
  });

  testWidgets('the separator stays where it was put, in every file', (
    tester,
  ) async {
    await openFile(tester, 'webhooks.ts', size: landscape);
    expect(code(tester).split, 0.5);
    await tester.dragFrom(const Offset(415, 200), const Offset(-200, 0));
    await tester.pumpAndSettle();
    final split = code(tester).split;
    expect(split, closeTo(0.26, 0.03));
    // The new file in between has no old version.
    for (var i = 0; i < 2; i++) {
      await tester.tap(find.byTooltip('Next file'));
      await tester.pumpAndSettle();
    }
    expect(code(tester).oldLines, isNotNull);
    expect(code(tester).split, split);
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    await tester.tap(fileRow('webhooks.ts'));
    await tester.pumpAndSettle();
    expect(code(tester).split, split);
  });

  testWidgets('sideways, the arrows are just before the turn button', (
    tester,
  ) async {
    await openFile(tester, 'deliver.ts', size: landscape);
    double left(String tooltip) =>
        tester.getTopLeft(find.byTooltip(tooltip)).dx;
    final order = [
      'Show all unchanged lines',
      'Previous file',
      'Next file',
      'Mark reviewed',
      'Previous change',
      'Next change',
      'Turn to portrait',
    ].map(left).toList();
    expect(order, [...order]..sort());
  });

  testWidgets('goes through the files in the order of the tree', (
    tester,
  ) async {
    await openFile(tester, 'webhooks.md');
    IconButton button(String tooltip) => tester.widget(
      find.ancestor(
        of: find.byTooltip(tooltip),
        matching: find.byType(IconButton),
      ),
    );
    expect(button('Previous file').onPressed, isNull);
    final names = <String>[];
    for (var i = 1; i <= 7; i++) {
      expect(find.text('File $i of 7'), findsOne);
      names.add(tester.widget<CodeToolbar>(find.byType(CodeToolbar)).title);
      if (i < 7) await tester.tap(find.byTooltip('Next file'));
      await tester.pumpAndSettle();
    }
    expect(names, [
      'webhooks.md',
      'webhooks.ts',
      'backoff.ts',
      'deliver.ts',
      'legacyRetry.ts',
      'types.ts',
      'deliver.test.ts',
    ]);
    expect(button('Next file').onPressed, isNull);
    await tester.tap(find.byTooltip('Previous file'));
    await tester.pumpAndSettle();
    await tapText(tester, 'File 6 of 7');
    expect(find.byType(FileViewerScreen), findsNothing);
  });

  testWidgets('the reviewed button and the file tree agree', (tester) async {
    await openFile(tester, 'deliver.ts');
    await tapText(tester, 'Mark reviewed');
    expect(find.text('Reviewed'), findsOne);
    await turnTo(tester, landscape);
    expect(find.byTooltip('Reviewed'), findsOne);
    await turnTo(tester, portrait);
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(find.text('1 of 7 reviewed'), findsOne);
    await tester.tap(fileRow('deliver.ts'));
    await tester.pumpAndSettle();
    await tapText(tester, 'Reviewed');
    expect(find.text('Mark reviewed'), findsOne);
  });

  testWidgets('a new or deleted file has no side by side view', (tester) async {
    await openFile(tester, 'backoff.ts', size: landscape);
    expect(find.text('Side by side'), findsNothing);
    expect(code(tester).oldLines, isNull);
    await tester.tap(find.byTooltip('Next file'));
    await tester.pumpAndSettle();
    expect(find.text('Side by side'), findsOne);
    await tester.tap(find.byTooltip('Next file'));
    await tester.pumpAndSettle();
    // Complete in its diff.
    expect(find.text('Full file'), findsNothing);
    expect(code(tester).lines, hasLength(3));
  });

  testWidgets('says why a file has no code to show', (tester) async {
    await openFile(tester, 'Icon.tsx', pullRequest: 'Rename every icon');
    expect(code(tester).lines, isNotEmpty);
    for (final (file, message) in [
      ('logo.png', 'This is not a text file.'),
      ('trash.svg', 'Only the name changed. It was assets/icons/bin.svg'),
      ('a-file-name', 'Too large to show: 20200 changed lines.'),
    ]) {
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), file);
      await tester.pumpAndSettle();
      // The middle of a very long name is not on screen.
      await tester.tapAt(tester.getTopLeft(fileRow(file)) + const Offset(5, 5));
      await tester.pumpAndSettle();
      expect(find.text(message), findsOne);
      expect(find.byType(CodeView), findsNothing);
    }
    // The renamed file can still be read.
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'trash');
    await tester.pumpAndSettle();
    await tester.tap(fileRow('trash.svg'));
    await tester.pumpAndSettle();
    await tapText(tester, 'Full file');
    expect(code(tester).lines, isNotEmpty);
  });

  testWidgets('an error can be tried again', (tester) async {
    await openFile(
      tester,
      'deliver.ts',
      beforeOpening: (provider) => provider.nextFailure = GitFailure.offline,
    );
    expect(find.textContaining('No connection'), findsOne);
    await tapText(tester, 'Try again');
    expect(code(tester).lines, hasLength(27));
  });

  testWidgets('contents that do not fit the diff are not shown', (
    tester,
  ) async {
    final provider = _ChangingProvider(content: 'something else');
    await openFile(tester, 'deliver.ts', provider: provider);
    // The diff itself can still be read, but without colours.
    expect(code(tester).lines, hasLength(27));
    expect(code(tester).lines[2]!.spans, isEmpty);
    await tapText(tester, 'Full file');
    expect(find.textContaining('Someone else changed this'), findsOne);
    provider.content = null;
    await tapText(tester, 'Try again');
    expect(code(tester).lines, hasLength(34));
  });

  testWidgets('opening unchanged lines tries to load the file again', (
    tester,
  ) async {
    final provider = _ChangingProvider(contentFailure: GitFailure.offline);
    await openFile(tester, 'types.ts', provider: provider);
    final before = code(tester).lines.length;
    await tapText(tester, 'unchanged lines');
    expect(find.textContaining('No connection'), findsOne);
    expect(code(tester).lines, hasLength(before));
    provider.contentFailure = null;
    await tapText(tester, 'unchanged lines');
    expect(code(tester).lines.length, greaterThan(before));
  });

  testWidgets('opening unchanged lines of an old diff loads the new one', (
    tester,
  ) async {
    final provider = _ChangingProvider(
      diff: '@@ -30 +30 @@\n-old\n+outdated\n',
    );
    await openFile(tester, 'types.ts', provider: provider);
    expect(code(tester).lines, hasLength(2));
    provider.diff = null;
    await tapText(tester, 'unchanged lines');
    expect(find.textContaining('The pull request has changed'), findsOne);
    final after = code(tester).lines.length;
    expect(after, greaterThan(2));
    await tapText(tester, 'unchanged lines');
    expect(code(tester).lines.length, greaterThan(after));
  });

  testWidgets('tells when lines that were opened early cannot load', (
    tester,
  ) async {
    final provider = _ChangingProvider(contentFailure: GitFailure.offline)
      ..contentDelay = const Duration(seconds: 5);
    // The diff shows before the content, so there is time for a tap.
    await openFile(tester, 'types.ts', provider: provider);
    await tester.tap(find.textContaining('unchanged line').first);
    await tester.pump();
    expect(find.byType(SnackBar), findsNothing);
    await tester.pump(const Duration(seconds: 5));
    await tester.pump();
    expect(find.textContaining('No connection'), findsOne);
    await tester.pumpAndSettle();
  });

  testWidgets('a deleted file never asks for its content', (tester) async {
    final provider = _ChangingProvider();
    await openFile(
      tester,
      'legacyRetry.ts',
      provider: provider,
      beforeOpening: (provider) => provider.nextFailure = GitFailure.offline,
    );
    await tapText(tester, 'Try again');
    expect(code(tester).lines, hasLength(3));
    expect(provider.contentRequests, 0);
  });

  testWidgets('a new commit opens after refreshing the files', (tester) async {
    final provider = _ChangingProvider()..commit = 'first';
    await openFile(tester, 'deliver.ts', provider: provider);
    await tapText(tester, 'Mark reviewed');
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(find.textContaining('1 of 7'), findsOne);
    provider.commit = 'second';
    await pullDown(tester, find.byType(ListView).last);
    expect(find.textContaining('0 of 7'), findsOne);
    await tester.tap(fileRow('deliver.ts'));
    await tester.pumpAndSettle();
    expect(provider.diffsAt, ['first', 'second']);
    expect(find.text('Mark reviewed'), findsOne);
  });

  testWidgets('a renamed file that is not text shows no code', (tester) async {
    final provider = _ChangingProvider(
      content: '\u0089PNG\r\n\u0000\u0000IHDR',
    );
    await openFile(
      tester,
      'trash.svg',
      pullRequest: 'Rename every icon',
      provider: provider,
    );
    expect(find.textContaining('Only the name changed'), findsOne);
    await tapText(tester, 'Full file');
    expect(find.text('This is not a text file.'), findsOne);
  });

  testWidgets('does not open lines that are too long', (tester) async {
    final provider = _ChangingProvider(
      diff: '@@ -3 +3 @@\n-old\n+new\n',
      content: 'a\n${'x' * 30000}\nnew\n',
    );
    await openFile(tester, 'types.ts', provider: provider);
    await tapText(tester, 'Show 2 unchanged lines');
    expect(find.text('Too large to show.'), findsOne);
    expect(code(tester).lines, hasLength(2));
    await tapText(tester, 'Full file');
    expect(find.byType(CodeView), findsNothing);
  });

  testWidgets('long lines are shown whole, but not side by side', (
    tester,
  ) async {
    final long = 'x' * 6000;
    final provider = _ChangingProvider(
      diff: '@@ -1 +1 @@\n-old\n+$long\n',
      content: '$long\n',
    );
    await openFile(tester, 'types.ts', provider: provider, size: landscape);
    expect(
      find.text('Some lines are too long to show side by side.'),
      findsOne,
    );
    await tapText(tester, 'Unified');
    expect(code(tester).lines, hasLength(2));
  });

  testWidgets('a diff can tell that a file is not text', (tester) async {
    final provider = _ChangingProvider(
      diff: 'diff --git a/a b/a\nBinary files a/a and b/a differ\n',
      content: 'PNG',
    );
    await openFile(tester, 'types.ts', provider: provider);
    expect(find.text('This is not a text file.'), findsOne);
    await tapText(tester, 'Full file');
    expect(find.text('This is not a text file.'), findsOne);
  });

  testWidgets('going through files faster than they load', (tester) async {
    final provider = await openFile(tester, 'webhooks.md');
    provider.delay = const Duration(seconds: 1);
    Future<void> tap(String tooltip) async {
      await tester.tap(find.byTooltip(tooltip));
      await tester.pump(const Duration(milliseconds: 100));
    }

    for (var i = 0; i < 4; i++) {
      await tap('Next file');
    }
    await tap('Previous file');
    expect(find.byType(CircularProgressIndicator), findsOne);
    await tester.pumpAndSettle();
    expect(find.text('File 4 of 7'), findsOne);
    expect(code(tester).lines, hasLength(27));
    expect(code(tester).lines[2]!.spans, isNotEmpty);
  });

  testWidgets('marks that cannot be saved are not shown', (tester) async {
    await openFile(tester, 'deliver.ts');
    storage.isFull = true;
    await tapText(tester, 'Mark reviewed');
    expect(find.textContaining('could not be saved'), findsOne);
    expect(find.text('Mark reviewed'), findsOne);
    // Not even when the stored marks cannot be read again.
    storage.isBroken = true;
    await tapText(tester, 'Mark reviewed');
    expect(find.text('Reviewed'), findsNothing);
    storage
      ..isFull = false
      ..isBroken = false;
    // The first tap reads the marks again.
    await tapText(tester, 'Mark reviewed');
    await tapText(tester, 'Mark reviewed');
    expect(find.text('Reviewed'), findsOne);
  });

  testWidgets('marks that cannot be read are read again', (tester) async {
    await openFile(
      tester,
      'deliver.ts',
      prepare: (_) => storage.isBroken = true,
    );
    ScaffoldMessenger.of(
      tester.element(find.byType(FileViewerScreen)),
    ).clearSnackBars();
    await tester.pumpAndSettle();
    await tapText(tester, 'Mark reviewed');
    expect(find.byType(SnackBar), findsOne);
    storage.isBroken = false;
    await tapText(tester, 'Mark reviewed');
    await tapText(tester, 'Mark reviewed');
    expect(find.text('Reviewed'), findsOne);
  });

  test('any file name fits in a link', () {
    const id = (repository: 'acme-pay/billing-api', number: 482);
    for (final path in [
      'src/a b.ts',
      'src/a&b=c?d#e+f%20.ts',
      'src/配信/[id].tsx',
      r'a\b"c.ts',
    ]) {
      final link = Uri.parse(filePath(id, path));
      expect(link.path, '/pull-requests/acme-pay/billing-api/482/file');
      expect(link.queryParameters, {'path': path});
    }
  });

  testWidgets('selected code can be shared', (tester) async {
    String? shared;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Share.invoke') shared = call.arguments as String;
        return null;
      },
    );
    await openFile(tester, 'deliver.ts');
    await tester.longPressAt(const Offset(60, 90));
    await tester.pumpAndSettle();
    await tapText(tester, 'Share');
    expect(shared, 'import');
  });

  testWidgets('the toolbar fits a small phone sideways while zoomed', (
    tester,
  ) async {
    await openFile(
      tester,
      'deliver.ts',
      size: const Size(568, 320),
      textScale: 2,
    );
    final a = await tester.startGesture(const Offset(200, 150));
    final b = await tester.startGesture(const Offset(200, 200), pointer: 9);
    await b.moveBy(const Offset(0, 50));
    await a.up();
    await b.up();
    await tester.pumpAndSettle();
    expect(find.byTooltip('Reset zoom'), findsOne);
    expect(tester.takeException(), isNull);
  });

  for (final (name, size, textScale) in [
    ('a small phone', const Size(320, 568), 1.0),
    ('a small phone held sideways', const Size(568, 320), 1.0),
    ('large text', const Size(360, 740), 2.0),
    ('large text sideways', const Size(740, 360), 2.0),
  ]) {
    testWidgets('fits $name', (tester) async {
      await openFile(
        tester,
        '配信.json',
        pullRequest: 'Rename every icon',
        size: size,
        textScale: textScale,
      );
      expect(tester.takeException(), isNull);
      await tapText(tester, 'Full');
      await tester.drag(find.byType(CodeView), const Offset(0, -50));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  }
}
