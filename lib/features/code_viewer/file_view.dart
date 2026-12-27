import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme.dart';
import '../../app/widgets/load_error.dart';
import '../../core/conflicts.dart';
import '../../core/diff.dart';
import '../../core/models.dart';
import '../../git_providers/providers.dart';
import '../comments/comment_thread_view.dart';
import '../comments/comment_threads.dart';
import '../comments/comments.dart';
import 'code_view.dart';
import 'conflict_row.dart';
import 'file_page.dart';
import 'file_versions.dart';
import 'gap_row.dart';
import 'image_comparison.dart';
import 'markdown_comparison.dart';
import 'size_comparison.dart';
import 'thread_places.dart';
import 'viewer_settings.dart';

/// The ways to look at a changed file.
///
/// A preview is what the file looks like to its readers: an image or a document.
enum FileLayout { unified, sideBySide, full, preview }

/// One changed file in one of the layouts. Loads what that layout needs.
class FileView extends ConsumerStatefulWidget {
  const FileView(
    this.version, {
    super.key,
    required this.layout,
    required this.controller,
    required this.topInset,
    required this.bottomInset,
    required this.target,
    required this.onTarget,
    this.openAt,
  });

  final FileVersion version;
  final FileLayout layout;
  final CodeViewController controller;
  final double topInset;
  final double bottomInset;

  /// What the user is writing, if anything.
  final CommentTarget? target;
  final ValueChanged<CommentTarget> onTarget;

  /// The id of the thread to show first, or null for the start of the file.
  final String? openAt;

  /// Files with more would be slow, and nobody reviews them on a phone.
  static const mostChangedLines = 20000;
  static const mostCharacters = 3000000;

  /// Only the part of a wrapped line that is on screen has to be drawn. A line
  /// that scrolls sideways is always drawn as a whole.
  static const longestLine = 20000;
  static const longestWrappedLine = 1000000;

  @override
  ConsumerState<FileView> createState() => _FileViewState();
}

const _tooLarge = 'Too large to show.';
const _tooLong = 'Some lines are too long to show without wrapping them.';

class _FileViewState extends ConsumerState<FileView> {
  /// The unchanged lines that the reader has opened, by [Gap.index]. They
  /// belong to one diff, because the gaps of another one are different.
  Map<int, Shown> _shown = const {};
  FileDiff? _shownIn;

  /// Kept until one of the things it was built from changes.
  FilePage? _page;
  late LineRows _rows;
  Object? _builtFrom;

  /// The threads whose replies show.
  final _openThreads = <String>{};

  /// The merge conflicts whose other version shows, by their first old line.
  final _openConflicts = <int>{};

  /// The resolved threads that the reader has opened.
  late final _unfolded = {?widget.openAt};
  final _threadKeys = <String, GlobalKey>{};
  final _editedKey = GlobalKey();

  /// Null once the reader has seen it.
  late String? _openAt = widget.openAt;

  ChangedFile get _file => widget.version.file;
  bool get _isDeleted => _file.change == FileChange.deleted;

  bool get _isSideBySide => widget.layout == FileLayout.sideBySide;
  bool get _isPreview => widget.layout == FileLayout.preview;

  @override
  Widget build(BuildContext context) {
    if (_file.isPhoto ||
        _file.isSvg && _file.isBinary ||
        _isPreview && _file.isSvg) {
      return _belowBars(ImageComparison(widget.version));
    }
    if (_isPreview) {
      return MarkdownComparison(
        widget.version,
        controller: widget.controller,
        topInset: widget.topInset,
        bottomInset: widget.bottomInset,
      );
    }
    final sizes = _belowBars(SizeComparison(widget.version));
    if (_file.isBinary) return sizes;
    final changed = _file.lines.added + _file.lines.removed;
    if (changed > FileView.mostChangedLines) {
      return _Message('Too large to show: $changed changed lines.');
    }
    final loadedDiff = ref.watch(fileDiffProvider(widget.version));
    if (loadedDiff.hasFailed) return _error(loadedDiff.error!);
    if (loadedDiff.value?.isBinary ?? false) return sizes;
    // A deleted file is complete in its diff.
    final loadedContent = _isDeleted
        ? null
        : ref.watch(fileContentProvider(widget.version));
    final diff = loadedDiff.value;
    if (diff != _shownIn) {
      _shownIn = diff;
      _shown = const {};
    }
    final allContent = loadedContent?.value;
    final wraps = _isSideBySide || ref.watch(wrapsLinesProvider);
    final problem = allContent == null
        ? null
        : _problemWith(allContent, wraps: wraps);
    final content = problem == null ? allContent : null;
    final isFull = widget.layout == FileLayout.full;
    if (isFull && (loadedContent?.hasFailed ?? false)) {
      return _error(loadedContent!.error!);
    }
    if (diff == null || (isFull && allContent == null)) {
      return const Center(child: CircularProgressIndicator());
    }
    if (diff.blocks.isEmpty && !isFull) {
      return _Message(switch (_file) {
        ChangedFile(:final oldPath?) =>
          'Only the name changed. It was $oldPath',
        ChangedFile(change: FileChange.modified) => 'No lines changed.',
        _ => 'This file is empty.',
      });
    }
    final showsAll = ref.watch(showsAllLinesProvider);
    if (!isFull && _file.hasBothVersions) {
      ref.listen(showsAllLinesProvider, (_, isOn) {
        if (isOn) unawaited(_loadUnchanged());
      });
    }
    // Hiding lines later hides the ones opened one by one too.
    if (showsAll) _shown = const {};
    if (showsAll &&
        !isFull &&
        _file.hasBothVersions &&
        _page == null &&
        loadedContent!.isLoading &&
        !loadedContent.hasValue) {
      // All lines have to come at once, or the file would open further down.
      return const Center(child: CircularProgressIndicator());
    }
    final changedLines = diff.blocks
        .expand((block) => block.lines)
        .map((line) => line.text);
    // Git does not say so when only the name of such a file has changed.
    if (isFull && _isBinary(allContent!)) return sizes;
    if (isFull ? problem : _problemWith(changedLines, wraps: wraps)
        case final problem?) {
      return _Message(
        problem,
        action: problem == _tooLong
            ? FilledButton(
                onPressed: () =>
                    ref.read(wrapsLinesProvider.notifier).choose(true),
                child: const Text('Wrap lines'),
              )
            : null,
      );
    }
    if (isFull && content!.isEmpty) {
      return const _Message('This file is empty.');
    }

    final tokens = _isDeleted
        ? null
        : ref.watch(fileColorsProvider(widget.version)).value;
    final hasConflicts = _file.isIn(
      ref.watch(conflictingFilesProvider(widget.version.revision.id)).current ??
          const {},
    );
    final conflicts = hasConflicts
        ? ref.watch(fileConflictsProvider(widget.version)).current
        : null;
    final source = (
      (widget.layout, diff, content, tokens, _shown, showsAll),
      conflicts,
    );
    if (source != _builtFrom) {
      _builtFrom = source;
      _page = switch (widget.layout) {
        FileLayout.unified => unifiedPage(
          diff,
          content: content,
          tokens: tokens,
          conflicts: conflicts,
          shown: _shown,
          showsAll: showsAll,
        ),
        FileLayout.sideBySide => sideBySidePage(
          diff,
          content: content,
          tokens: tokens,
          conflicts: conflicts,
          shown: _shown,
          showsAll: showsAll,
        ),
        _ => fullPage(diff, content!, tokens: tokens, conflicts: conflicts),
      };
      _rows = LineRows(_page!, diff);
    }
    final page = _page!;
    final threads = [
      for (final thread
          in ref.watch(threadsProvider(widget.version.revision.id)) ??
              const <CommentThread>[])
        if (thread.place?.path == _file.path) thread,
    ];
    final placed = placeThreads(threads, _rows);
    return CodeView(
      key: ValueKey(widget.layout),
      lines: page.lines,
      oldLines: page.oldLines,
      controller: widget.controller,
      topInset: widget.topInset,
      bottomInset: widget.bottomInset,
      tintChanges: !isFull,
      wraps: wraps,
      split: ref.watch(splitProvider),
      onSplit: ref.read(splitProvider.notifier).choose,
      insets: _insets(page, placed, hasConflicts: hasConflicts, wraps: wraps),
      comments: {
        for (final MapEntry(key: row, value: threads) in placed.entries)
          row: threads.every((each) => each.thread.isResolved),
      },
      onComment: (column, first, last) {
        final lines = linesOfRows(page, column, first, last);
        if (lines == null) return;
        widget.onTarget((
          place: (path: _file.path, lines: lines),
          replyTo: null,
          editing: null,
        ));
      },
      focus: switch (widget.target?.place?.lines) {
        final lines? => _rows.of(lines),
        null => null,
      },
      focusedInset: _focusedInset(threads),
      isFocusHigh: widget.target == null,
    );
  }

  /// The comment that the user changes, the thread that they answer, or the one
  /// that the file opens at.
  GlobalKey? _focusedInset(List<CommentThread> threads) {
    if (widget.target?.editing != null) return _editedKey;
    final id = widget.target?.replyTo?.id ?? _openAt;
    if (id == null) return null;
    for (final thread in threads) {
      if (!thread.all.any((each) => each.comment.id == id)) continue;
      WidgetsBinding.instance.addPostFrameCallback((_) => _openAt = null);
      return _threadKeys[thread.id];
    }
    return null;
  }

  Map<int, Widget> _insets(
    FilePage page,
    Map<int, List<PlacedThread>> threads, {
    required bool hasConflicts,
    required bool wraps,
  }) {
    final comments = commentsProvider(widget.version.revision.id);
    final insets = <int, List<Widget>>{
      if (ref.watch(comments).hasFailed)
        -1: [
          _LoadFailed(
            'The comments could not load.',
            onRetry: () => ref.invalidate(comments),
          ),
        ],
    };
    void add(int row, Widget inset) => (insets[row] ??= []).add(inset);
    void addThreads({required bool atLines}) {
      for (final MapEntry(key: row, value: placed) in threads.entries) {
        for (final (:thread, :isAtLine) in placed) {
          if (isAtLine == atLines) add(row, _thread(thread, isAtLine));
        }
      }
    }

    page.unfinished.forEach((row, sides) => add(row, FileEndNote(sides)));
    if (hasConflicts) _addConflicts(page, add, wraps: wraps);
    addThreads(atLines: true);
    page.gaps.forEach(
      (row, gap) => add(
        row,
        GapRow(
          gap,
          shown: _shown[gap.index] ?? (top: 0, bottom: 0),
          onShow: (shown) => _show(gap, shown),
        ),
      ),
    );
    // About lines that are not shown, such as those in the gap above.
    addThreads(atLines: false);
    return {
      for (final MapEntry(key: row, value: widgets) in insets.entries)
        row: widgets.length == 1
            ? widgets.single
            : Column(mainAxisSize: MainAxisSize.min, children: widgets),
    };
  }

  /// A row below every merge conflict, or a note above the code when there is
  /// something else to say.
  void _addConflicts(
    FilePage page,
    void Function(int row, Widget inset) add, {
    required bool wraps,
  }) {
    final id = widget.version.revision.id;
    final provider = fileConflictsProvider(widget.version);
    final loaded = ref.watch(provider);
    if (loaded.hasFailed) {
      return add(
        -1,
        _LoadFailed(
          'The merge conflicts could not load.',
          onRetry: () => loadAgain(ref, id, provider),
        ),
      );
    }
    final conflicts = loaded.value;
    if (conflicts == null) return;
    final branch =
        ref.watch(pullRequestProvider(id)).value?.destinationBranch ??
        'the other branch';
    if (conflicts.isDeletedThere) {
      add(-1, ConflictNote('Conflict: $branch deleted or renamed this file.'));
    } else if (conflicts.all.isEmpty) {
      add(
        -1,
        ConflictNote('This file conflicts with $branch, but not in its lines.'),
      );
    }
    final last = <Conflict, int>{
      for (final lines in [?page.oldLines, page.lines])
        for (final (row, line) in lines.indexed) ?line?.conflict: row,
    };
    for (final conflict in conflicts.all) {
      // Without a line of its own, it is where lines were removed.
      final row =
          last[conflict] ??
          _rows.after(FileSide.now, conflict.newFirst - 1).row;
      add(
        row,
        ConflictRow(
          conflict,
          branch: branch,
          wraps: wraps,
          isOpen: _openConflicts.contains(conflict.oldFirst),
          onToggle: () => setState(() {
            if (!_openConflicts.remove(conflict.oldFirst)) {
              _openConflicts.add(conflict.oldFirst);
            }
          }),
        ),
      );
    }
  }

  Widget _thread(CommentThread thread, bool isAtLine) {
    final lines = thread.place!.lines;
    final hasPending = thread.hasPendingReply;
    final isOpen = hasPending || _openThreads.contains(thread.id);
    // So that it folds when the user resolves it.
    if (!thread.isResolved) _unfolded.remove(thread.id);
    return Container(
      key: _threadKeys[thread.id] ??= GlobalKey(),
      padding: const EdgeInsets.fromLTRB(12, 0, 5, 2),
      decoration: BoxDecoration(
        color: context.colors.commentGround,
        border: Border(bottom: BorderSide(color: context.colors.divider)),
      ),
      child: CommentThreadView(
        widget.version.revision.id,
        thread,
        target: widget.target,
        editedKey: _editedKey,
        label: isAtLine && lines!.first == lines.last
            ? null
            : lines == null
            ? 'Whole file'
            : linesLabel(lines),
        isUnfolded: _unfolded.contains(thread.id),
        onUnfold: () => _toggle(_unfolded, thread),
        isOpen: isOpen,
        // What could not be sent must not get out of sight.
        onToggle: hasPending ? null : () => _toggle(_openThreads, thread),
        onTarget: (target) {
          // The reply will show among the others.
          if (target.replyTo != null) _openThreads.add(thread.id);
          widget.onTarget(target);
        },
      ),
    );
  }

  void _toggle(Set<String> threads, CommentThread thread) => setState(() {
    if (!threads.remove(thread.id)) threads.add(thread.id);
  });

  /// Text has no zero characters. Git looks for them near the start too.
  static bool _isBinary(List<String> lines) =>
      lines.take(100).any((line) => line.contains('\u0000'));

  /// Why these lines cannot show, or null when they can.
  static String? _problemWith(Iterable<String> lines, {required bool wraps}) {
    var characters = 0, longest = 0;
    for (final line in lines) {
      characters += line.length;
      if (line.length > longest) longest = line.length;
    }
    if (characters > FileView.mostCharacters ||
        longest > FileView.longestWrappedLine) {
      return _tooLarge;
    }
    return longest > FileView.longestLine && !wraps ? _tooLong : null;
  }

  /// Leaves the room that the bars need. They never hide where nothing scrolls.
  Widget _belowBars(Widget child) => Padding(
    padding: EdgeInsets.only(top: widget.topInset, bottom: widget.bottomInset),
    child: child,
  );

  void _show(Gap gap, Shown shown) {
    setState(() => _shown = {..._shown, gap.index: shown});
    unawaited(_loadUnchanged());
  }

  /// Loads the content again if that has failed, and tells why unchanged lines
  /// cannot show. They appear as soon as it has loaded.
  Future<void> _loadUnchanged() async {
    final version = widget.version;
    final content = fileContentProvider(version);
    final loaded = ref.read(content);
    void tell(String text) => ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
    try {
      final lines = await (loaded.hasFailed && !isOutdated(loaded.error)
          ? ref.refresh(content.future)
          : ref.read(content.future));
      if (!mounted) return;
      final wraps = _isSideBySide || ref.read(wrapsLinesProvider);
      if (_problemWith(lines, wraps: wraps) case final problem?) tell(problem);
    } on Object catch (error) {
      if (!mounted || version != widget.version) return;
      if (!isOutdated(error)) return tell(errorMessage(error));
      // Another tap may have started this already.
      if (!ref.read(content).hasFailed) return;
      tell('The pull request has changed, so it is loading again.');
      _loadAgain();
    }
  }

  Widget _error(Object error) => LoadError(error: error, onRetry: _loadAgain);

  /// Loads what has failed. When the pull request has changed, that is
  /// everything, because any part of it can be the old one.
  void _loadAgain() {
    final version = widget.version;
    final diff = fileDiffProvider(version);
    if (_isDeleted) return ref.invalidate(diff);
    final content = fileContentProvider(version);
    if (isOutdated(ref.read(content).error)) {
      ref
        ..invalidate(pullRequestProvider(version.revision.id))
        ..invalidate(changedFilesProvider(version.revision.id))
        ..invalidate(diff)
        ..invalidate(content);
      return;
    }
    if (ref.read(diff).hasFailed) ref.invalidate(diff);
    if (ref.read(content).hasFailed) ref.invalidate(content);
  }
}

class _LoadFailed extends StatelessWidget {
  const _LoadFailed(this.text, {required this.onRetry});

  final String text;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Container(
    color: context.colors.commentGround,
    padding: const EdgeInsets.only(left: 12, right: 5),
    child: Row(
      children: [
        Expanded(child: Text(text, style: const TextStyle(fontSize: 13))),
        SmallButton('Try again', onPressed: onRetry),
      ],
    ),
  );
}

class _Message extends StatelessWidget {
  const _Message(this.text, {this.action});

  final String text;

  /// What to do about it, if anything.
  final Widget? action;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 88),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        spacing: 16,
        children: [
          Text(
            text,
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 16, color: context.colors.mutedInk),
          ),
          ?action,
        ],
      ),
    ),
  );
}
