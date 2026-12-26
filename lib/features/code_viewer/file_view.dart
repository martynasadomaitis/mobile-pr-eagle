import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme.dart';
import '../../app/widgets/load_error.dart';
import '../../core/diff.dart';
import '../../core/models.dart';
import '../../git_providers/git_provider.dart';
import '../../git_providers/providers.dart';
import '../comments/comment_thread_view.dart';
import '../comments/comment_threads.dart';
import '../comments/comments.dart';
import 'code_view.dart';
import 'file_page.dart';
import 'gap_row.dart';
import 'thread_places.dart';
import 'viewer_settings.dart';

/// The ways to look at a changed file.
enum FileLayout { unified, sideBySide, full }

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
  static const longestLine = 20000;

  /// Wrapping longer lines over the width of half a screen is slow, and nobody
  /// can compare them.
  static const longestLineBesideAnother = 5000;

  @override
  ConsumerState<FileView> createState() => _FileViewState();
}

const _binary = 'This is not a text file.';
const _tooLarge = 'Too large to show.';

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

  /// The resolved threads that the reader has opened.
  late final _unfolded = {?widget.openAt};
  final _threadKeys = <String, GlobalKey>{};
  final _editedKey = GlobalKey();

  /// Null once the reader has seen it.
  late String? _openAt = widget.openAt;

  ChangedFile get _file => widget.version.file;
  bool get _isDeleted => _file.change == FileChange.deleted;

  @override
  Widget build(BuildContext context) {
    final changed = _file.lines.added + _file.lines.removed;
    if (_file.isBinary) return const _Message(_binary);
    if (changed > FileView.mostChangedLines) {
      return _Message('Too large to show: $changed changed lines.');
    }
    final loadedDiff = ref.watch(fileDiffProvider(widget.version));
    if (loadedDiff.hasFailed) return _error(loadedDiff.error!);
    if (loadedDiff.value?.isBinary ?? false) return const _Message(_binary);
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
    final content = allContent == null || _isTooLarge(allContent)
        ? null
        : allContent;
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
    if (isFull ? content == null : _isTooLarge(changedLines)) {
      return const _Message(_tooLarge);
    }
    const longest = FileView.longestLineBesideAnother;
    if (widget.layout == FileLayout.sideBySide &&
        changedLines
            .followedBy(content ?? const [])
            .any((line) => line.length > longest)) {
      return const _Message('Some lines are too long to show side by side.');
    }
    // Git does not say so when only the name of such a file has changed.
    if (isFull && _isBinary(content!)) return const _Message(_binary);
    if (isFull && content!.isEmpty) {
      return const _Message('This file is empty.');
    }

    final tokens = _isDeleted
        ? null
        : ref.watch(fileColorsProvider(widget.version)).value;
    final source = (widget.layout, diff, content, tokens, _shown, showsAll);
    if (source != _builtFrom) {
      _builtFrom = source;
      _page = switch (widget.layout) {
        FileLayout.unified => unifiedPage(
          diff,
          content: content,
          tokens: tokens,
          shown: _shown,
          showsAll: showsAll,
        ),
        FileLayout.sideBySide => sideBySidePage(
          diff,
          content: content,
          tokens: tokens,
          shown: _shown,
          showsAll: showsAll,
        ),
        FileLayout.full => fullPage(diff, content!, tokens: tokens),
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
      split: ref.watch(splitProvider),
      onSplit: ref.read(splitProvider.notifier).choose,
      insets: _insets(page, placed),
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
    Map<int, List<PlacedThread>> threads,
  ) {
    final comments = commentsProvider(widget.version.revision.id);
    final insets = <int, List<Widget>>{
      if (ref.watch(comments).hasFailed)
        -1: [_CommentsFailed(onRetry: () => ref.invalidate(comments))],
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

  static bool _isTooLarge(Iterable<String> lines) {
    var characters = 0;
    for (final line in lines) {
      characters += line.length;
      if (line.length > FileView.longestLine ||
          characters > FileView.mostCharacters) {
        return true;
      }
    }
    return false;
  }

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
      final lines = await (loaded.hasFailed && !_isConflict(loaded.error)
          ? ref.refresh(content.future)
          : ref.read(content.future));
      if (mounted && _isTooLarge(lines)) tell(_tooLarge);
    } on Object catch (error) {
      if (!mounted || version != widget.version) return;
      if (!_isConflict(error)) return tell(errorMessage(error));
      // Another tap may have started this already.
      if (!ref.read(content).hasFailed) return;
      tell('The pull request has changed, so it is loading again.');
      _loadAgain();
    }
  }

  static bool _isConflict(Object? error) =>
      error is GitException && error.failure == GitFailure.conflict;

  Widget _error(Object error) => LoadError(error: error, onRetry: _loadAgain);

  /// Loads what has failed. When the pull request has changed, that is
  /// everything, because any part of it can be the old one.
  void _loadAgain() {
    final version = widget.version;
    final diff = fileDiffProvider(version);
    if (_isDeleted) return ref.invalidate(diff);
    final content = fileContentProvider(version);
    if (_isConflict(ref.read(content).error)) {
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

class _CommentsFailed extends StatelessWidget {
  const _CommentsFailed({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Container(
    color: context.colors.commentGround,
    padding: const EdgeInsets.only(left: 12, right: 5),
    child: Row(
      children: [
        const Expanded(
          child: Text(
            'The comments could not load.',
            style: TextStyle(fontSize: 13),
          ),
        ),
        SmallButton('Try again', onPressed: onRetry),
      ],
    ),
  );
}

class _Message extends StatelessWidget {
  const _Message(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 88),
      child: Text(
        text,
        textAlign: TextAlign.center,
        style: TextStyle(fontSize: 16, color: context.colors.mutedInk),
      ),
    ),
  );
}
