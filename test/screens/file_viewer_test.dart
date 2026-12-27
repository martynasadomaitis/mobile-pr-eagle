import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:pr_eagle/app/router.dart';
import 'package:pr_eagle/app/widgets/sideways.dart';
import 'package:pr_eagle/app/widgets/toolbar.dart';
import 'package:pr_eagle/core/models.dart';
import 'package:pr_eagle/features/code_viewer/code_document.dart';
import 'package:pr_eagle/features/code_viewer/code_toolbar.dart';
import 'package:pr_eagle/features/code_viewer/code_view.dart';
import 'package:pr_eagle/features/code_viewer/file_viewer_screen.dart';
import 'package:pr_eagle/features/code_viewer/image_screen.dart';
import 'package:pr_eagle/features/code_viewer/markdown_comparison.dart';
import 'package:pr_eagle/features/code_viewer/gap_row.dart';
import 'package:pr_eagle/features/code_viewer/image_comparison.dart';
import 'package:pr_eagle/git_providers/demo/demo_git_provider.dart';
import 'package:pr_eagle/git_providers/demo/demo_images.dart';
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

  /// Every version of every file.
  Uint8List? bytes;

  /// Every file before and after the change.
  (String, String)? documents;
  bool bytesAreTooLarge = false;

  /// Makes the changes of the destination branch fail to load.
  bool failsDestination = false;
  Duration destinationDelay = Duration.zero;

  @override
  Future<String> destinationDiff(Revision revision, ChangedFile file) async {
    await Future<void>.delayed(destinationDelay);
    if (failsDestination) throw const GitException(GitFailure.offline);
    return super.destinationDiff(revision, file);
  }

  /// Other files of the repository, by path, before and after the change.
  Map<String, (Uint8List?, Uint8List?)>? repository;

  /// Every file that was asked for, such as `now a/b.png`.
  final repositoryRequests = <String>[];

  /// Changed files besides the usual ones.
  List<ChangedFile> alsoChanged = const [];

  /// Whether Git takes every file for binary.
  bool isBinary = false;

  @override
  Future<Uint8List> fileBytes(
    Revision revision,
    ChangedFile file,
    FileSide side,
  ) async {
    if (bytesAreTooLarge) throw const GitException(GitFailure.tooLarge);
    if (documents case (final old, final now)?) {
      return utf8.encode(side == FileSide.old ? old : now);
    }
    return bytes ?? await super.fileBytes(revision, file, side);
  }

  @override
  Future<Uint8List> repositoryFile(
    Revision revision,
    String path,
    FileSide side,
  ) async {
    final repository = this.repository;
    if (repository == null) return super.repositoryFile(revision, path, side);
    repositoryRequests.add('${side.name} $path');
    if (contentFailure case final failure?) throw GitException(failure);
    await Future<void>.delayed(contentDelay);
    final (old, now) = repository[path] ?? (null, null);
    return (side == FileSide.old ? old : now) ??
        (throw const GitException(GitFailure.notFound));
  }

  @override
  Future<int> fileSize(
    Revision revision,
    ChangedFile file,
    FileSide side,
  ) async => (await super.fileBytes(revision, file, side)).length;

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
        isBinary: isBinary || file.isBinary,
        fingerprint: '${file.fingerprint} ${commit ?? ''}',
      ),
    ...alsoChanged,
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

/// A white PNG image. Few bytes, however large it is.
Uint8List _whitePng(int width, int height) {
  final file = BytesBuilder()..add(newLogo.take(8).toList());
  void number(int value) =>
      file.add((ByteData(4)..setUint32(0, value)).buffer.asUint8List());
  void part(String name, List<int> content) {
    final bytes = [...name.codeUnits, ...content];
    var check = 0xFFFFFFFF;
    for (final byte in bytes) {
      check ^= byte;
      for (var i = 0; i < 8; i++) {
        check = check.isOdd ? (check >> 1) ^ 0xEDB88320 : check >> 1;
      }
    }
    number(content.length);
    file.add(bytes);
    number(check ^ 0xFFFFFFFF);
  }

  final size = ByteData(13)
    ..setUint32(0, width)
    ..setUint32(4, height)
    // One bit for each pixel.
    ..setUint8(8, 1);
  part('IHDR', size.buffer.asUint8List());
  final row = [0, ...List.filled((width / 8).ceil(), 0xFF)];
  part('IDAT', zlib.encode([for (var i = 0; i < height; i++) ...row]));
  part('IEND', const []);
  return file.takeBytes();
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
    bool isImage = false,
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
    await (isImage ? waitForImages(tester) : tester.pumpAndSettle());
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
    await openFile(
      tester,
      'trash.svg',
      pullRequest: 'Rename every icon',
      isImage: true,
    );
    await tapText(tester, 'Diff');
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
      ('icons.woff2', 'This is not a text file.'),
      ('trash.svg', 'Only the name changed. It was assets/icons/bin.svg'),
      ('a-file-name', 'Too large to show: 20200 changed lines.'),
    ]) {
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), file);
      await tester.pumpAndSettle();
      // The middle of a very long name is not on screen.
      await tester.tapAt(tester.getTopLeft(fileRow(file)) + const Offset(5, 5));
      if (file == 'trash.svg') {
        await waitForImages(tester);
        await tapText(tester, 'Diff');
      }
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
    await tapText(tester, 'Full');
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
      isImage: true,
    );
    await tapText(tester, 'Diff');
    expect(find.textContaining('Only the name changed'), findsOne);
    await tapText(tester, 'Full');
    expect(find.text('This is not a text file.'), findsOne);
  });

  testWidgets('does not open lines that are too long', (tester) async {
    final provider = _ChangingProvider(
      diff: '@@ -3 +3 @@\n-old\n+new\n',
      content: 'a\n${'x' * 30000}\nnew\n',
    );
    await openFile(tester, 'types.ts', provider: provider);
    await tapText(tester, 'Show 2 unchanged lines');
    expect(find.textContaining('without wrapping'), findsOne);
    expect(code(tester).lines, hasLength(2));
    await tapText(tester, 'Full file');
    expect(find.byType(CodeView), findsNothing);
    await tapText(tester, 'Wrap lines');
    expect(code(tester).lines, hasLength(3));
    expect(code(tester).wraps, isTrue);
  });

  testWidgets('a file of one long line can be read by wrapping it', (
    tester,
  ) async {
    await openFile(tester, 'names.min.json', pullRequest: 'Rename every icon');
    expect(find.byType(CodeView), findsNothing);
    await tapText(tester, 'Wrap lines');
    final [removed!, added!] = code(tester).lines;
    expect(removed.text.length, greaterThan(20000));
    expect(added.newParts, isNotEmpty);
    // Side by side it wraps anyway.
    await turnTo(tester, landscape);
    expect(code(tester).oldLines, hasLength(1));
  });

  testWidgets('commenting on a very tall line does not move it', (
    tester,
  ) async {
    await openFile(tester, 'names.min.json', pullRequest: 'Rename every icon');
    await tapText(tester, 'Wrap lines');
    await tester.drag(find.byType(CodeView), const Offset(0, -5000));
    await tester.pumpAndSettle();
    final view = tester.state<CodeViewState>(find.byType(CodeView));
    final corner = tester.getTopLeft(find.byType(CodeView));
    int top() => view.positionAt(const Offset(200, 200)).offset;
    final before = top();
    expect(before, greaterThan(5000));
    await tester.tapAt(corner + const Offset(12, 200));
    await tester.pumpAndSettle();
    expect(find.textContaining('Comment on'), findsOne);
    expect(top(), before);
  });

  testWidgets('wrapping keeps the place when more lines appear', (
    tester,
  ) async {
    // The unchanged line is too long to show without wrapping, so the colours
    // arrive only together with it.
    final words = 'some words ' * 12;
    await openFile(
      tester,
      'types.ts',
      provider: _ChangingProvider(
        diff: [
          '@@ -1,200 +1,200 @@',
          for (var i = 1; i <= 200; i++) '-old $i $words',
          for (var i = 1; i <= 200; i++) '+new $i $words',
        ].join('\n'),
        content: [
          for (var i = 1; i <= 200; i++) 'new $i $words',
          'x' * 25000,
        ].join('\n'),
      ),
    );
    await tester.drag(find.byType(CodeView), const Offset(0, -3000));
    await tester.pumpAndSettle();
    final view = tester.state<CodeViewState>(find.byType(CodeView));
    int top() => view.positionAt(const Offset(100, 100)).line;
    final before = top();
    expect(before, greaterThan(100));
    // Shows the toolbar again.
    for (final tip in ['Wrap long lines', 'Do not wrap long lines']) {
      tester
          .widget<ToolbarButton>(
            find.ancestor(
              of: find.byTooltip(tip, skipOffstage: false),
              matching: find.byType(ToolbarButton, skipOffstage: false),
            ),
          )
          .onPressed!();
      await tester.pumpAndSettle();
      expect(top(), closeTo(before, 1));
    }
  });

  testWidgets('a button wraps lines in every file', (tester) async {
    await openFile(tester, 'deliver.ts');
    double hiddenWidth() => tester
        .state<ScrollableState>(
          find
              .descendant(
                of: find.byType(CodeView),
                matching: find.byWidgetPredicate(
                  (widget) =>
                      widget is Scrollable &&
                      widget.axisDirection == AxisDirection.right,
                ),
              )
              .first,
        )
        .position
        .maxScrollExtent;
    expect(hiddenWidth(), greaterThan(0));
    await tester.drag(find.byType(CodeView), const Offset(-60, 0));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Wrap long lines'));
    await tester.pumpAndSettle();
    expect(hiddenWidth(), 0);
    await tapText(tester, 'Full file');
    expect(code(tester).wraps, isTrue);
    await tester.tap(find.byTooltip('Next file'));
    await tester.pumpAndSettle();
    expect(code(tester).wraps, isTrue);
    await tester.tap(find.byTooltip('Previous file'));
    await tester.pumpAndSettle();
    await tapText(tester, 'Diff');
    await turnTo(tester, landscape);
    // They always wrap there.
    expect(code(tester).oldLines, isNotNull);
    expect(find.byTooltip('Do not wrap long lines'), findsNothing);
    await tapText(tester, 'Unified');
    await tester.tap(find.byTooltip('Do not wrap long lines'));
    await tester.pumpAndSettle();
    expect(code(tester).wraps, isFalse);
  });

  testWidgets('the toolbar fits on a small phone held sideways', (
    tester,
  ) async {
    await openFile(
      tester,
      'arrow.svg',
      pullRequest: 'Rename every icon',
      size: const Size(640, 360),
      textScale: 1.3,
      isImage: true,
    );
    await tapText(tester, 'Split');
    final a = await tester.startGesture(const Offset(200, 150));
    final b = await tester.startGesture(const Offset(200, 200), pointer: 9);
    await b.moveBy(const Offset(0, 50));
    await a.up();
    await b.up();
    await tester.pumpAndSettle();
    // Now it has every button that there is. Too many would be an error.
    await tapText(tester, 'Unified');
    for (final tip in [
      'Reset zoom',
      'Wrap long lines',
      'Show all unchanged lines',
      'Turn to portrait',
    ]) {
      expect(find.byTooltip(tip), findsOne);
    }
    expect(find.text('Image'), findsOne);
  });

  group('merge conflicts', () {
    const icons = 'Rename every icon';
    int marked(WidgetTester tester) =>
        code(tester).lines.where((line) => line?.conflict != null).length;

    testWidgets('are marked, with what the other branch has', (tester) async {
      await openFile(tester, 'Icon.tsx', pullRequest: icons);
      expect(find.textContaining('Conflict  '), findsOne);
      final lines = code(tester).lines;
      expect(marked(tester), inInclusiveRange(10, 16));
      expect(
        lines.where((line) => line!.kind == LineKind.context),
        everyElement(
          isA<CodeLine>().having((it) => it.conflict, 'conflict', isNull),
        ),
      );
      expect(find.text('Conflict with main'), findsNWidgets(2));
      expect(find.textContaining('tries'), findsNothing);
      await tester.tap(find.text('Show theirs').first);
      await tester.pumpAndSettle();
      expect(find.textContaining('tries'), findsOne);
      await tapText(tester, 'Hide');
      expect(find.textContaining('tries'), findsNothing);

      // The other views have them too.
      await tapText(tester, 'Full file');
      expect(marked(tester), 12);
      await tapText(tester, 'Diff');
      await turnTo(tester, landscape);
      expect(marked(tester), 12);
      expect(
        code(tester).oldLines!.where((line) => line?.conflict != null),
        hasLength(4),
      );
      expect(tester.takeException(), isNull);

      // This file has none.
      await tester.tap(find.byTooltip('Next file'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Conflict  '), findsNothing);
      expect(marked(tester), 0);
    });

    testWidgets('do not move the code when they load later', (tester) async {
      final provider = _ChangingProvider()
        ..destinationDelay = const Duration(seconds: 5);
      await openApp(tester, provider: provider);
      await tester.dragUntilVisible(
        find.textContaining(icons),
        find.byType(ListView),
        const Offset(0, -200),
      );
      await tester.pumpAndSettle();
      await tapText(tester, icons);
      await tapText(tester, 'Files');
      await tester.enterText(find.byType(TextField), 'Icon.tsx');
      await tester.pumpAndSettle();
      await tester.tap(fileRow('Icon.tsx'));
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      // Past the first conflict, on a screen that leaves enough to scroll.
      tester.view.physicalSize = const Size(390, 440);
      await tester.pump(const Duration(milliseconds: 100));
      final gap = find.text('Show 24 unchanged lines', skipOffstage: false);
      await tester.dragFrom(
        const Offset(200, 350),
        Offset(0, 130 - tester.getCenter(gap).dy),
      );
      await tester.pump(const Duration(milliseconds: 500));
      expect(marked(tester), 0);
      final before = tester.getCenter(gap).dy;
      expect(before, inInclusiveRange(80, 300));
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      expect(marked(tester), greaterThan(0));
      expect(tester.getCenter(gap).dy, closeTo(before, 1));
    });

    testWidgets('say when the other branch deleted the file', (tester) async {
      await openFile(tester, 'Icon12.tsx', pullRequest: icons);
      expect(
        find.text('Conflict: main deleted or renamed this file.'),
        findsOne,
      );
      expect(marked(tester), 0);
    });

    testWidgets('can load again', (tester) async {
      final provider = _ChangingProvider()..failsDestination = true;
      await openFile(
        tester,
        'Icon.tsx',
        pullRequest: icons,
        provider: provider,
      );
      expect(find.text('The merge conflicts could not load.'), findsOne);
      expect(marked(tester), 0);
      provider.failsDestination = false;
      await tapText(tester, 'Try again');
      expect(find.text('Conflict with main'), findsWidgets);
    });

    testWidgets('fit a small phone', (tester) async {
      await openFile(tester, 'Icon.tsx', pullRequest: icons, textScale: 2);
      await turnTo(tester, const Size(320, 568));
      await tester.dragUntilVisible(
        find.text('Show theirs'),
        find.byType(CodeView),
        const Offset(0, -100),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Show theirs').first);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  });

  group('images', () {
    const icons = 'Rename every icon';
    Finder imageOf(String name) => find.descendant(
      of: find.byType(InteractiveViewer),
      matching: find.bySemanticsLabel('$name image'),
    );

    testWidgets('show the old one above the new one', (tester) async {
      final old = imageOf('Old');
      final now = imageOf('New');
      await openFile(tester, 'logo.png', pullRequest: icons, isImage: true);
      expect(find.byType(CodeView), findsNothing);
      expect(find.textContaining('160 × 80 · 438 B'), findsOne);
      expect(find.textContaining('240 × 120 · 524 B · +86 B'), findsOne);
      // At the same scale, so that the difference in size shows.
      expect(tester.getSize(now).width, tester.getSize(old).width * 1.5);
      expect(tester.getRect(old).bottom, lessThan(tester.getRect(now).top));
      // There is no code to wrap or open.
      for (final tip in ['Wrap long lines', 'Show all unchanged lines']) {
        expect(find.byTooltip(tip), findsNothing);
      }
      expect(find.text('Diff'), findsNothing);

      await turnTo(tester, landscape);
      expect(tester.getRect(old).right, lessThan(tester.getRect(now).left));
    });

    /// Moves two fingers apart around [centre].
    Future<void> zoomIn(WidgetTester tester, Offset centre) async {
      final a = await tester.startGesture(centre - const Offset(20, 0));
      final b = await tester.startGesture(centre + const Offset(20, 0));
      for (var i = 0; i < 5; i++) {
        await a.moveBy(const Offset(-10, 0));
        await b.moveBy(const Offset(10, 0));
        await tester.pump();
      }
      await a.up();
      await b.up();
      await tester.pumpAndSettle();
    }

    testWidgets('zoom and move on their own', (tester) async {
      final old = imageOf('Old');
      final now = imageOf('New');
      await openFile(tester, 'logo.png', pullRequest: icons, isImage: true);
      final oldBefore = tester.getRect(old), before = tester.getRect(now);
      await zoomIn(tester, before.center);
      final zoomed = tester.getRect(now);
      expect(zoomed.width, greaterThan(1.5 * before.width));
      await tester.drag(now, const Offset(60, 0));
      await tester.pumpAndSettle();
      expect(tester.getRect(now).left, greaterThan(zoomed.left + 20));
      expect(tester.getRect(old), oldBefore);

      final moved = tester.getRect(now);
      await zoomIn(tester, oldBefore.center);
      expect(tester.getRect(old).width, greaterThan(1.5 * oldBefore.width));
      expect(tester.getRect(now), moved);
    });

    testWidgets('keep the zoom and the place when the phone turns', (
      tester,
    ) async {
      final now = imageOf('New');
      await openFile(tester, 'logo.png', pullRequest: icons, isImage: true);
      final before = tester.getRect(now);
      await zoomIn(tester, before.center);
      await tester.drag(now, const Offset(40, 0));
      await tester.pumpAndSettle();
      // The part of the image in the middle of its place.
      double middle() {
        final place = tester.getRect(
          find.ancestor(of: now, matching: find.byType(InteractiveViewer)),
        );
        final image = tester.getRect(now);
        return (place.center.dx - image.left) / image.width;
      }

      final zoomed = tester.getRect(now);
      final part = middle();
      expect(part, isNot(closeTo(0.5, 0.01)));
      await turnTo(tester, landscape);
      expect(middle(), closeTo(part, 0.001));
      await turnTo(tester, portrait);
      expect(tester.getRect(now).left, closeTo(zoomed.left, 0.01));
      expect(tester.getRect(now).width, closeTo(zoomed.width, 0.01));
    });

    for (final size in [portrait, landscape]) {
      final isWide = size == landscape;
      testWidgets('the separator moves, '
          '${isWide ? 'sideways' : 'up and down'}', (tester) async {
        final old = imageOf('Old');
        final now = imageOf('New');
        await openFile(
          tester,
          'logo.png',
          pullRequest: icons,
          size: size,
          provider: _ChangingProvider()..bytes = _whitePng(400, 400),
          isImage: true,
        );
        final before = tester.getSize(now);
        expect(tester.getSize(old), before);
        // The place of the new image.
        Rect place() => tester.getRect(
          find.ancestor(of: now, matching: find.byType(InteractiveViewer)),
        );
        // Just beside the line, on the image that it makes smaller.
        Offset line() => isWide
            ? place().centerLeft - const Offset(15, 0)
            : Offset(place().center.dx, place().top - 45);
        Offset by(double distance) =>
            isWide ? Offset(distance, 0) : Offset(0, distance);

        await tester.dragFrom(line(), by(-160));
        await tester.pumpAndSettle();
        expect(tester.getSize(old).width, lessThan(before.width));
        expect(tester.getSize(now).width, greaterThanOrEqualTo(before.width));

        // Some of the other one always stays.
        await tester.dragFrom(line(), by(-2000));
        await tester.pumpAndSettle();
        expect(find.textContaining('Old'), findsOne);
        expect(
          isWide ? place().width : place().height,
          greaterThan((isWide ? size.width : size.height) * 0.7),
        );
        final end = place();

        // It is remembered between files.
        await tester.tap(find.byTooltip('Previous file'));
        await waitForImages(tester);
        await tester.tap(find.byTooltip('Next file'));
        await waitForImages(tester);
        expect(place(), end);

        // It settles in the middle.
        final room = tester.getRect(find.byType(ImageComparison));
        final way = isWide
            ? room.center.dx - line().dx - 15
            : room.center.dy - line().dy - 15;
        await tester.dragFrom(line(), by(way + 4));
        await tester.pumpAndSettle();
        final places = [
          for (final image in [old, now])
            tester.getSize(
              find.ancestor(
                of: image,
                matching: find.byType(InteractiveViewer),
              ),
            ),
        ];
        expect(places.first, places.last);
      });
    }

    testWidgets('a zoomed one can lose all its room and get it back', (
      tester,
    ) async {
      await openFile(
        tester,
        'logo.png',
        pullRequest: icons,
        size: const Size(320, 480),
        textScale: 2,
        isImage: true,
      );
      final old = imageOf('Old'), now = imageOf('New');
      Rect place(Finder image) => tester.getRect(
        find.ancestor(of: image, matching: find.byType(InteractiveViewer)),
      );
      await zoomIn(tester, place(old).center);
      final before = tester.getSize(now).width;
      Offset line() => place(old).bottomCenter;
      await tester.dragFrom(line(), const Offset(0, -400));
      await tester.pumpAndSettle();
      expect(tester.getSize(old).isEmpty, isTrue);
      expect(tester.getSize(now).width, greaterThan(before));
      await tester.dragFrom(line(), const Offset(0, 400));
      await tester.pumpAndSettle();
      expect(tester.getSize(now).isEmpty, isTrue);
      expect(
        tester.getRect(old).center,
        offsetMoreOrLessEquals(place(old).center, epsilon: 0.5),
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('a tap opens one on the whole screen', (tester) async {
      final old = imageOf('Old');
      final now = imageOf('New');
      await openFile(tester, 'logo.png', pullRequest: icons, isImage: true);
      await tester.tap(now);
      await waitForImages(tester);
      expect(find.byType(ImageScreen), findsOne);
      expect(find.textContaining('240 × 120 · 524 B'), findsOne);
      expect(old, findsNothing);
      expect(tester.getSize(now).width, portrait.width);

      await zoomIn(tester, tester.getCenter(now));
      expect(tester.getSize(now), const Size(390, 195));
      final zoomed = tester.getRect(now);
      expect(zoomed.width, greaterThan(1.5 * portrait.width));
      await tester.drag(now, const Offset(60, 0));
      await tester.pumpAndSettle();
      expect(tester.getRect(now).left, greaterThan(zoomed.left + 20));

      // Another tap hides the toolbar, which could cover something.
      final back = find.byTooltip('Back').hitTestable();
      expect(back, findsOne);
      await tester.tap(find.byType(ImageScreen));
      await tester.pumpAndSettle();
      expect(back, findsNothing);
      await tester.tap(find.byType(ImageScreen));
      await tester.pumpAndSettle();
      await tester.tap(back);
      await tester.pumpAndSettle();
      expect(find.byType(ImageScreen), findsNothing);
      expect(old, findsOne);
    });

    testWidgets('a deleted one has only an old version', (tester) async {
      await openFile(
        tester,
        'old-banner.png',
        pullRequest: icons,
        isImage: true,
      );
      expect(find.bySemanticsLabel('Old image'), findsOne);
      expect(find.bySemanticsLabel('New image'), findsNothing);
      expect(find.textContaining('360 × 90 · 729 B'), findsOne);
    });

    testWidgets('an SVG file opens as an image, and also shows as code', (
      tester,
    ) async {
      await openFile(tester, 'arrow.svg', pullRequest: icons, isImage: true);
      expect(find.byType(CodeView), findsNothing);
      expect(find.bySemanticsLabel('Old image'), findsOne);
      expect(find.textContaining('48 × 48'), findsNWidgets(2));

      // The next one does too, but not a file without an image.
      Future<void> go(String tip) async {
        await tester.tap(find.byTooltip(tip));
        await waitForImages(tester);
      }

      await go('Next file');
      expect(find.text('names.min.json'), findsOne);
      expect(find.text('Image'), findsNothing);
      await go('Next file');
      expect(find.text('trash.svg'), findsOne);
      expect(find.bySemanticsLabel('New image'), findsOne);

      // The code stays chosen for other SVG files, and only for them.
      await tapText(tester, 'Full');
      expect(code(tester).lines, hasLength(3));
      await go('Previous file');
      expect(find.byTooltip('Wrap long lines'), findsOne);
      await go('Previous file');
      expect(find.text('arrow.svg'), findsOne);
      expect(code(tester).tintChanges, isFalse);
      await tapText(tester, 'Diff');
      await go('Next file');
      await go('Next file');
      expect(find.textContaining('Only the name changed'), findsOne);
    });

    testWidgets('an SVG file opens as code at a comment', (tester) async {
      await openApp(tester);
      GoRouter.of(tester.element(find.byType(Scaffold))).push(
        filePath(
          (repository: 'acme-pay/design-system', number: 1204),
          'assets/icons/arrow.svg',
          thread: '1',
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(CodeView), findsOne);
      await tester.tap(find.text('Image'));
      await waitForImages(tester);
      expect(find.byType(CodeView), findsNothing);
    });

    for (final file in ['logo.png', 'arrow.svg']) {
      testWidgets('a broken $file still shows its size', (tester) async {
        await openFile(
          tester,
          file,
          pullRequest: icons,
          provider: _ChangingProvider()..bytes = Uint8List(2048),
          isImage: true,
        );
        expect(find.text('This image cannot be shown.'), findsNWidgets(2));
        expect(find.textContaining('2 KB · Same size'), findsOne);
      });
    }

    testWidgets('one with a good start and a broken rest', (tester) async {
      final bytes = Uint8List.fromList(newLogo)..fillRange(144, 508, 7);
      await openFile(
        tester,
        'logo.png',
        pullRequest: icons,
        provider: _ChangingProvider()..bytes = bytes,
        isImage: true,
      );
      expect(find.textContaining('240 × 120 · 524 B'), findsNWidgets(2));
      expect(find.text('This image cannot be shown.'), findsNWidgets(2));
    });

    testWidgets('an SVG file without a size of its own', (tester) async {
      const drawing =
          '<svg xmlns="http://www.w3.org/2000/svg" width="100%" height="100%">'
          '<circle r="5"/></svg>';
      await openFile(
        tester,
        'arrow.svg',
        pullRequest: icons,
        provider: _ChangingProvider()
          ..bytes = Uint8List.fromList(drawing.codeUnits),
        isImage: true,
      );
      expect(find.text('This image cannot be shown.'), findsNWidgets(2));
      expect(find.textContaining('Infinity'), findsNothing);
    });

    testWidgets('an SVG file that Git takes for binary has no code', (
      tester,
    ) async {
      await openFile(
        tester,
        'arrow.svg',
        pullRequest: icons,
        provider: _ChangingProvider()..isBinary = true,
        isImage: true,
      );
      expect(find.bySemanticsLabel('Old image'), findsOne);
      expect(find.text('Diff'), findsNothing);
    });

    testWidgets('have the same scale with large text', (tester) async {
      await openFile(
        tester,
        'logo.png',
        pullRequest: icons,
        textScale: 2,
        provider: _ChangingProvider()..bytes = _whitePng(108, 240),
        isImage: true,
      );
      expect(
        tester.getSize(find.bySemanticsLabel('Old image')),
        tester.getSize(find.bySemanticsLabel('New image')),
      );
    });

    testWidgets('a long and very thin one', (tester) async {
      await openFile(
        tester,
        'logo.png',
        pullRequest: icons,
        provider: _ChangingProvider()..bytes = _whitePng(2, 12000),
        isImage: true,
      );
      expect(find.bySemanticsLabel('New image'), findsOne);
      expect(find.text('This image cannot be shown.'), findsNothing);
    });

    testWidgets('one with very many pixels shows only its sizes', (
      tester,
    ) async {
      await openFile(
        tester,
        'logo.png',
        pullRequest: icons,
        provider: _ChangingProvider()..bytes = _whitePng(8000, 7000),
        isImage: true,
      );
      expect(
        find.text('This image is too large to show on a phone.'),
        findsOne,
      );
      expect(find.text('New size'), findsOne);
    });

    testWidgets('a very large one shows only its sizes', (tester) async {
      await openFile(
        tester,
        'logo.png',
        pullRequest: icons,
        provider: _ChangingProvider()..bytesAreTooLarge = true,
        isImage: true,
      );
      expect(
        find.text('This image is too large to show on a phone.'),
        findsOne,
      );
      for (final text in ['438 B', '524 B', '+86 B (+19.6%)']) {
        expect(find.text(text), findsOne);
      }
    });

    testWidgets('one that does not load can be tried again', (tester) async {
      await openFile(
        tester,
        'logo.png',
        pullRequest: icons,
        isImage: true,
        beforeOpening: (provider) => provider.nextFailure = GitFailure.offline,
      );
      expect(find.textContaining('No connection'), findsOne);
      await tester.tap(find.text('Try again'));
      await waitForImages(tester);
      expect(find.bySemanticsLabel('Old image'), findsOne);
    });
  });

  group('the preview of a Markdown file', () {
    /// The row with this text.
    Finder rowOf(String text) => find
        .ancestor(
          of: find.textContaining(text, findRichText: true),
          matching: find.byType(CustomPaint),
        )
        .first;

    CodeViewController controller(WidgetTester tester) =>
        tester.widget<CodeToolbar>(find.byType(CodeToolbar)).controller;

    /// A document of many paragraphs, some with other words in it.
    String document({bool isNew = false}) => [
      for (var i = 0; i < 300; i++)
        i % 50 == 20
            ? 'Paragraph $i is ${isNew ? 'new' : 'old'}'
            : 'Paragraph $i ${'and more words ' * (i % 9)}',
    ].join('\n\n');

    Future<void> openDocument(
      WidgetTester tester, {
      String? old,
      String? now,
    }) => openFile(
      tester,
      'webhooks.md',
      provider: _ChangingProvider()
        ..documents = (old ?? document(), now ?? document(isNew: true)),
    );

    testWidgets('shows the old part above the new one, or beside it', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await openFile(tester, 'webhooks.md');
      await tapText(tester, 'Preview');
      expect(find.byType(CodeView), findsNothing);
      // There is no code to wrap or open.
      for (final tip in ['Wrap long lines', 'Show all unchanged lines']) {
        expect(find.byTooltip(tip), findsNothing);
      }
      final old = rowOf('within 30 seconds'), now = rowOf('within 10 seconds');
      expect(
        tester.getRect(old).bottom,
        lessThanOrEqualTo(tester.getRect(now).top),
      );
      expect(find.text('Webhooks', findRichText: true), findsOne);
      expect(find.bySemanticsLabel(RegExp('Removed:')), findsOne);
      expect(find.bySemanticsLabel(RegExp('Added:')), findsNWidgets(4));

      await turnTo(tester, landscape);
      final left = find.textContaining('30 seconds', findRichText: true);
      final right = find.textContaining('10 seconds', findRichText: true);
      expect(tester.getTopLeft(left).dy, tester.getTopLeft(right).dy);
      expect(tester.getRect(left).right, lessThan(tester.getRect(right).left));
      // Unchanged parts are on both sides.
      expect(find.text('Webhooks', findRichText: true), findsNWidgets(2));
      semantics.dispose();

      // The next file has none.
      await tester.tap(find.byTooltip('Next file'));
      await tester.pumpAndSettle();
      expect(find.byType(CodeView), findsOne);
      await tester.tap(find.byTooltip('Previous file'));
      await tester.pumpAndSettle();
      expect(find.byType(CodeView), findsNothing);
    });

    testWidgets('the arrows lead from change to change', (tester) async {
      await openDocument(tester);
      await tapText(tester, 'Preview');
      expect(controller(tester).hasPreviousChange, isFalse);
      // Just below the toolbar of two rows.
      Future<void> go(String tip, int paragraph) async {
        await tester.tap(find.byTooltip(tip));
        await tester.pumpAndSettle();
        final top = tester.getRect(rowOf('Paragraph $paragraph is old')).top;
        expect(top, inInclusiveRange(80, 100), reason: '$paragraph');
      }

      for (final paragraph in [20, 70, 120, 170, 220, 270]) {
        await go('Next change', paragraph);
      }
      expect(controller(tester).hasNextChange, isFalse);
      await go('Previous change', 220);
      await go('Previous change', 170);
      // By hand, they start from what is on screen.
      await tester.drag(find.byType(CustomScrollView), const Offset(0, -300));
      await tester.pumpAndSettle();
      await tester.drag(find.byType(CustomScrollView), const Offset(0, 130));
      await tester.pumpAndSettle();
      await go('Previous change', 170);

      // The top can be reached again.
      for (var i = 0; i < 30; i++) {
        await tester.drag(find.byType(CustomScrollView), const Offset(0, 1500));
      }
      await tester.pumpAndSettle();
      final first = find.text('Paragraph 0', findRichText: true);
      expect(tester.getTopLeft(first).dy, inInclusiveRange(80, 110));
    });

    testWidgets('the bars hide while scrolling down', (tester) async {
      await openDocument(tester);
      await tapText(tester, 'Preview');
      expect(controller(tester).toolbarVisible, isTrue);
      await tester.drag(find.byType(CustomScrollView), const Offset(0, -600));
      await tester.pumpAndSettle();
      expect(controller(tester).toolbarVisible, isFalse);
      await tester.drag(find.byType(CustomScrollView), const Offset(0, 200));
      await tester.pumpAndSettle();
      expect(controller(tester).toolbarVisible, isTrue);
    });

    testWidgets('turning the phone keeps the place', (tester) async {
      await openDocument(tester);
      await tapText(tester, 'Preview');
      await tester.tap(find.byTooltip('Next change'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Next change'));
      await tester.pumpAndSettle();
      for (final size in [landscape, portrait]) {
        await turnTo(tester, size);
        final row = rowOf('Paragraph 70 is old');
        expect(tester.getRect(row).top, inInclusiveRange(40, 110));
      }
    });

    testWidgets('the arrows lead far back after scrolling by hand', (
      tester,
    ) async {
      final lines = [
        for (var i = 0; i < 1000; i++) 'Line $i ${'word ' * (i % 60)}',
      ];
      await openDocument(
        tester,
        old: ['Paragraph 1 is old', ...lines].join('\n\n'),
        now: ['Paragraph 1 is new', ...lines].join('\n\n'),
      );
      await tapText(tester, 'Preview');
      for (var i = 0; i < 12; i++) {
        await tester.drag(find.byType(CustomScrollView), const Offset(0, -900));
        await tester.pump();
      }
      await tester.drag(find.byType(CustomScrollView), const Offset(0, 150));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Previous change'));
      await tester.pumpAndSettle();
      final top = tester.getRect(rowOf('Paragraph 1 is old')).top;
      expect(top, inInclusiveRange(80, 100));
      expect(controller(tester).hasPreviousChange, isFalse);
    });

    testWidgets('the other views do not lose its place', (tester) async {
      await openDocument(tester);
      await tapText(tester, 'Preview');
      for (var i = 0; i < 3; i++) {
        await tester.tap(find.byTooltip('Next change'));
        await tester.pumpAndSettle();
      }
      await tapText(tester, 'Diff');
      await tapText(tester, 'Preview');
      final top = tester.getRect(rowOf('Paragraph 120 is old')).top;
      expect(top, inInclusiveRange(80, 100));
      // Another file starts at its top.
      await tester.tap(find.byTooltip('Next file'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Previous file'));
      await tester.pumpAndSettle();
      expect(find.text('Paragraph 0', findRichText: true), findsOne);
    });

    testWidgets('copied text keeps its paragraphs', (tester) async {
      String? copied;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            copied = (call.arguments as Map)['text'] as String;
          }
          return null;
        },
      );
      await openDocument(tester, old: 'one\n\ntwo', now: 'one\n\ntwo');
      await tapText(tester, 'Preview');
      Offset at(String text, Alignment side) =>
          side.withinRect(tester.getRect(find.text(text, findRichText: true)));
      final press = await tester.startGesture(at('one', Alignment.center));
      await tester.pump(const Duration(seconds: 1));
      await press.moveTo(at('two', Alignment.center));
      await press.up();
      await tester.pumpAndSettle();
      await tapText(tester, 'Copy');
      expect(copied, 'one\n\ntwo');
    });

    testWidgets('an arrow to a change at the end leaves nothing empty', (
      tester,
    ) async {
      await openDocument(
        tester,
        old: '${document()}\n\nThe old end',
        now: '${document()}\n\nThe new end',
      );
      await tapText(tester, 'Preview');
      await tester.tap(find.byTooltip('Next change'));
      await tester.pumpAndSettle();
      // Just above the bar with the files.
      final end = tester.getRect(rowOf('The new end')).bottom;
      expect(end, inInclusiveRange(780, 800));
      expect(controller(tester).hasNextChange, isFalse);
      await tester.drag(find.byType(CustomScrollView), const Offset(0, -300));
      await tester.pumpAndSettle();
      expect(tester.getRect(rowOf('The new end')).bottom, end);
    });

    testWidgets('a short document ends where it ends', (tester) async {
      await openDocument(tester, old: 'a\n\nold', now: 'a\n\nnew');
      await tapText(tester, 'Preview');
      final before = tester.getRect(rowOf('old'));
      await tester.tap(find.byTooltip('Next change'));
      await tester.pumpAndSettle();
      expect(tester.getRect(rowOf('old')), before);
      expect(controller(tester).toolbarVisible, isTrue);
    });

    /// The part of the screen that a text gets on its side.
    Rect placeOf(WidgetTester tester, String text) => tester.getRect(
      find
          .ancestor(
            of: find.text(text, findRichText: true),
            matching: find.byType(SidewaysColumn),
          )
          .first,
    );

    testWidgets('the separator gives one side more room', (tester) async {
      final filler = 'and more words ' * 20;
      await openDocument(tester, old: 'old $filler', now: 'new $filler');
      await tapText(tester, 'Preview');
      await turnTo(tester, landscape);
      Rect old() => placeOf(tester, 'old $filler'.trim());
      Rect now() => placeOf(tester, 'new $filler'.trim());
      Offset textAt(String text) => tester.getTopLeft(
        find.text('$text $filler'.trim(), findRichText: true),
      );
      expect(old().width, 422);
      expect(now().left, 422);
      final height = old().height;

      // It can be dragged from just beside it.
      await tester.dragFrom(const Offset(407, 300), const Offset(-211, 0));
      await tester.pumpAndSettle();
      expect(old().width, closeTo(211, 1));
      expect(now().left, closeTo(211, 1));
      // The wider side decides where lines wrap, so no row gets taller.
      expect(old().height, lessThan(height));
      expect(old().height, now().height);

      // The narrow side scrolls sideways alone.
      final before = (textAt('old'), textAt('new'));
      await tester.dragFrom(const Offset(120, 100), const Offset(-80, 0));
      await tester.pumpAndSettle();
      expect(textAt('old').dx, lessThan(before.$1.dx - 40));
      expect(textAt('new'), before.$2);
      await tester.dragFrom(const Offset(600, 100), const Offset(-80, 0));
      await tester.pumpAndSettle();
      expect(textAt('new'), before.$2);

      // The code beside each other has it at the same place.
      await tapText(tester, 'Side by side');
      expect(code(tester).split, closeTo(0.25, 0.01));
      await tapText(tester, 'Preview');
      expect(old().width, closeTo(211, 1));

      // It stops before the edge, and settles in the middle.
      await tester.dragFrom(const Offset(211, 300), const Offset(900, 0));
      await tester.pumpAndSettle();
      expect(old().width, closeTo(844 * 0.9, 0.1));
      await tester.dragFrom(Offset(old().right, 300), const Offset(-330, 0));
      await tester.pumpAndSettle();
      expect(old().width, 422);
      expect(textAt('old').dx, 14);
      expect(tester.takeException(), isNull);
    });

    testWidgets('dragging the separator keeps the place', (tester) async {
      await openDocument(tester);
      await tapText(tester, 'Preview');
      await turnTo(tester, landscape);
      for (var i = 0; i < 8; i++) {
        await tester.drag(find.byType(CustomScrollView), const Offset(0, -250));
      }
      await tester.pumpAndSettle();
      // The first row that starts below the toolbar.
      double topOf(Element text) =>
          (text.renderObject! as RenderBox).localToGlobal(Offset.zero).dy;
      final top = find
          .textContaining('Paragraph', findRichText: true)
          .evaluate()
          .where((it) => it.widget is RichText && topOf(it) > 50)
          .reduce((a, b) => topOf(a) <= topOf(b) ? a : b);
      final text = (top.widget as RichText).text.toPlainText();
      double y() =>
          tester.getTopLeft(find.text(text, findRichText: true).first).dy;
      final before = y();
      final drag = await tester.startGesture(const Offset(422, 250));
      for (var i = 0; i < 30; i++) {
        await drag.moveBy(const Offset(-10, 0));
        await tester.pump();
        expect(y(), closeTo(before, 30), reason: '$i');
      }
      await drag.up();
      await tester.pumpAndSettle();
      expect(y(), closeTo(before, 30));
      expect(tester.takeException(), isNull);
    });

    testWidgets('a wide table moves before the side that it is on', (
      tester,
    ) async {
      final cells = [for (var i = 0; i < 12; i++) 'column$i'];
      final table = [
        '|${cells.join('|')}|',
        '|${cells.map((_) => '---').join('|')}|',
        '|${cells.join('|')}|',
      ].join('\n');
      await openDocument(tester, old: 'old\n\n$table', now: 'new\n\n$table');
      await tapText(tester, 'Preview');
      await turnTo(tester, landscape);
      await tester.dragFrom(const Offset(422, 300), const Offset(-122, 0));
      await tester.pumpAndSettle();
      double x(String text) =>
          tester.getTopLeft(find.text(text, findRichText: true).first).dx;
      final before = (x('old'), x('column0'));
      final y = tester
          .getCenter(find.text('column0', findRichText: true).first)
          .dy;
      await tester.dragFrom(Offset(150, y), const Offset(-80, 0));
      await tester.pumpAndSettle();
      expect(x('old'), before.$1);
      expect(x('column0'), lessThan(before.$2 - 40));
      // Beside the table, the side moves.
      await tester.dragFrom(const Offset(150, 300), const Offset(-80, 0));
      await tester.pumpAndSettle();
      expect(x('old'), lessThan(before.$1 - 40));
      // The page still scrolls up and down, and the separator passes a table.
      await tester.dragFrom(Offset(300, y), const Offset(122, 0));
      await tester.pumpAndSettle();
      expect(placeOf(tester, 'old').width, 422);
    });

    group('images', () {
      Finder imageOf(String name) => find.descendant(
        of: find.byType(MarkdownComparison),
        matching: find.bySemanticsLabel(name),
      );

      /// [images] are in the folder of the document.
      Future<_ChangingProvider> openImages(
        WidgetTester tester, {
        required String old,
        required String now,
        Map<String, (Uint8List?, Uint8List?)> images = const {},
        List<ChangedFile> alsoChanged = const [],
        GitFailure? failure,
      }) async {
        final provider = _ChangingProvider(contentFailure: failure)
          ..documents = (old, now)
          ..alsoChanged = alsoChanged
          ..repository = {
            for (final MapEntry(:key, :value) in images.entries)
              'docs/$key': value,
          };
        await openFile(tester, 'webhooks.md', provider: provider);
        await tapText(tester, 'Preview');
        await waitForImages(tester);
        return provider;
      }

      testWidgets('show, and open on the whole screen', (tester) async {
        final provider = await openImages(
          tester,
          old: 'old\n\n![A logo](logo.png)',
          now: 'new\n\n![A logo](logo.png)',
          images: {'logo.png': (newLogo, newLogo)},
        );
        expect(tester.getSize(imageOf('A logo')), const Size(240, 120));
        await turnTo(tester, landscape);
        await waitForImages(tester);
        expect(imageOf('A logo'), findsNWidgets(2));
        // An image that did not change loads once.
        expect(provider.repositoryRequests, ['now docs/logo.png']);

        await tester.tap(imageOf('A logo').first);
        await tester.pumpAndSettle();
        expect(find.byType(ImageScreen), findsOne);
        expect(find.text('A logo'), findsOne);
        expect(find.text('240 × 120 · 524 B'), findsOne);
      });

      testWidgets('get smaller to fit, also in a table and a list', (
        tester,
      ) async {
        await openImages(
          tester,
          old: '',
          now:
              '![a](logo.png)\n\n- ![b](logo.png)\n\n> ![c](logo.png)\n\n'
              '| x | y |\n|---|---|\n| ![d](logo.png) | ![e](logo.png) |',
          images: {'logo.png': (null, newLogo)},
        );
        tester.view.physicalSize = const Size(200, 600);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        final size = tester.getSize(imageOf('a'));
        expect(size.width, 172);
        expect(size.height, closeTo(86, 0.1));
        for (final name in ['b', 'c']) {
          final size = tester.getSize(imageOf(name));
          expect(size.width, lessThan(172));
          expect(size.width / size.height, closeTo(2, 0.01));
        }
        // The table scrolls sideways.
        expect(tester.getSize(imageOf('d')).width, 200);
      });

      testWidgets('one that changed counts as a change', (tester) async {
        await openImages(
          tester,
          old: '![A logo](logo.png)',
          now: '![A logo](logo.png)',
          images: {'logo.png': (oldLogo, newLogo)},
          alsoChanged: const [
            ChangedFile(
              path: 'docs/logo.png',
              change: FileChange.modified,
              fingerprint: 'logo',
              isBinary: true,
            ),
          ],
        );
        expect(imageOf('A logo'), findsNWidgets(2));
        expect(tester.getSize(imageOf('A logo').first).width, 160);
        expect(tester.getSize(imageOf('A logo').last).width, 240);
        expect(find.bySemanticsLabel(RegExp('Removed:')), findsOne);
      });

      testWidgets('of a deleted document are the old ones', (tester) async {
        final provider = _ChangingProvider()
          ..documents = ('![A logo](logo.png)', '')
          ..repository = {'docs/logo.png': (oldLogo, null)}
          ..alsoChanged = const [
            ChangedFile(
              path: 'docs/logo.png',
              change: FileChange.deleted,
              fingerprint: 'logo',
              isBinary: true,
            ),
            ChangedFile(
              path: 'docs/gone.md',
              change: FileChange.deleted,
              fingerprint: 'gone',
            ),
          ];
        await openFile(tester, 'gone.md', provider: provider);
        await tapText(tester, 'Preview');
        await waitForImages(tester);
        expect(tester.getSize(imageOf('A logo')).width, 160);
      });

      testWidgets('say why they do not show', (tester) async {
        final provider = await openImages(
          tester,
          old: '',
          now:
              '![a](https://example.com/a.png)\n\n![b](none.png)\n\n'
              '![](../none.png)\n\n![d](text.png)',
          images: {'text.png': (null, utf8.encode('text'))},
        );
        for (final note in [
          '[image: a]',
          '[image not found: b]',
          '[image not found: none.png]',
          '[image cannot be shown: d]',
        ]) {
          expect(find.text(note), findsOne);
        }
        expect(provider.repositoryRequests, hasLength(3));
      });

      testWidgets('can load again', (tester) async {
        final provider = await openImages(
          tester,
          old: '',
          now: '![a](logo.png)',
          images: {'logo.png': (null, newLogo)},
          failure: GitFailure.offline,
        );
        provider.contentFailure = null;
        await tapText(tester, 'tap to try again');
        await waitForImages(tester);
        expect(imageOf('a'), findsOne);
      });

      testWidgets('do not move what is on screen when they load', (
        tester,
      ) async {
        final provider = _ChangingProvider()
          ..contentDelay = const Duration(seconds: 2)
          ..repository = {'docs/logo.png': (newLogo, newLogo)};
        final document = [
          '![a](logo.png)',
          for (var i = 0; i < 60; i++) 'Paragraph $i',
        ].join('\n\n');
        provider.documents = (document, document);
        await openFile(tester, 'webhooks.md', provider: provider);
        await tapText(tester, 'Preview');
        await tester.drag(find.byType(CustomScrollView), const Offset(0, -200));
        await tester.pump();
        final text = find.text('Paragraph 8', findRichText: true);
        final before = tester.getTopLeft(text).dy;
        await tester.pump(const Duration(seconds: 3));
        await waitForImages(tester);
        expect(tester.getTopLeft(text).dy, closeTo(before, 0.1));
        // It is there after scrolling back.
        await tester.drag(find.byType(CustomScrollView), const Offset(0, 500));
        await tester.pumpAndSettle();
        expect(tester.getSize(imageOf('a')).height, 120);
        expect(tester.getTopLeft(imageOf('a')).dy, inInclusiveRange(80, 110));
      });
    });

    testWidgets('an empty one says so', (tester) async {
      await openDocument(tester, old: '', now: '\n');
      await tapText(tester, 'Preview');
      expect(find.text('This file is empty.'), findsOne);
      await turnTo(tester, landscape);
      expect(find.text('This file is empty.'), findsOne);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a very long one shows only its sizes', (tester) async {
      await openDocument(tester, now: 'word ' * 110000);
      await tapText(tester, 'Preview');
      expect(find.text('This document is too large to preview.'), findsOne);
    });

    testWidgets('fits a small phone', (tester) async {
      await openFile(
        tester,
        'webhooks.md',
        size: const Size(320, 568),
        textScale: 2,
      );
      await tapText(tester, 'Preview');
      await turnTo(tester, const Size(568, 320));
      expect(find.byTooltip('Turn to portrait'), findsOne);
      expect(tester.takeException(), isNull);
    });
  });

  testWidgets('a binary file shows how its size has changed', (tester) async {
    await openFile(
      tester,
      'icons.woff2',
      pullRequest: 'Rename every icon',
      beforeOpening: (provider) => provider.nextFailure = GitFailure.offline,
    );
    expect(find.textContaining('Its size could not load'), findsOne);
    await tapText(tester, 'Try again');
    for (final text in ['48.2 KB', '51.4 KB', '+3.2 KB (+6.6%)']) {
      expect(find.text(text), findsOne);
    }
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
