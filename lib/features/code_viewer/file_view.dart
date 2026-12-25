import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme.dart';
import '../../app/widgets/load_error.dart';
import '../../core/diff.dart';
import '../../core/models.dart';
import '../../git_providers/git_provider.dart';
import '../../git_providers/providers.dart';
import 'code_view.dart';
import 'file_page.dart';
import 'gap_row.dart';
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
  });

  final FileVersion version;
  final FileLayout layout;
  final CodeViewController controller;
  final double topInset;
  final double bottomInset;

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
  Object? _builtFrom;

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
    }
    final page = _page!;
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
      insets: {
        for (final MapEntry(key: row, value: sides) in page.unfinished.entries)
          row: FileEndNote(sides),
        for (final MapEntry(key: row, value: gap) in page.gaps.entries)
          row: GapRow(
            gap,
            shown: _shown[gap.index] ?? (top: 0, bottom: 0),
            onShow: (shown) => _show(gap, shown),
          ),
      },
    );
  }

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
        style: const TextStyle(fontSize: 16, color: AppColors.mutedInk),
      ),
    ),
  );
}
