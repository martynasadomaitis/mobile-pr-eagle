import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme.dart';
import '../../app/widgets/dark_header.dart';
import '../../app/widgets/load_error.dart';
import '../../app/widgets/toolbar.dart';
import '../../core/models.dart';
import '../../git_providers/git_provider.dart';
import '../../git_providers/providers.dart';
import '../comments/comment_composer.dart';
import '../comments/comments.dart';
import '../file_tree/file_tree.dart';
import '../reviewed_files/reviewed_files.dart';
import '../reviewed_files/toggle_reviewed.dart';
import 'code_toolbar.dart';
import 'code_view.dart';
import 'file_view.dart';
import 'viewer_settings.dart';

/// The changed files of a pull request, one at a time.
class FileViewerScreen extends ConsumerStatefulWidget {
  const FileViewerScreen(this.id, {super.key, required this.path, this.thread});

  final PullRequestId id;

  /// Of the file to open first.
  final String path;

  /// The id of a comment thread to open that file at, or null for its start.
  final String? thread;

  @override
  ConsumerState<FileViewerScreen> createState() => _FileViewerScreenState();
}

class _FileViewerScreenState extends ConsumerState<FileViewerScreen> {
  late String _path = widget.path;
  late var _controller = _newController();
  late String? _openAt = widget.thread;

  /// What the user is writing, if anything.
  CommentTarget? _target;

  /// The full file or the preview, when the reader has chosen that instead of the
  /// diff. A file that does not have it opens as a diff.
  FileLayout? _insteadOfDiff;

  /// The same for SVG files, once the reader has chosen. They open as images.
  ({FileLayout? insteadOfDiff})? _svgChoice;

  /// Side by side needs the width of a phone held sideways. There it is what
  /// the diff opens as, until the reader chooses the unified one.
  bool _unifiedWhenWide = false;

  @override
  void dispose() {
    // Lets the other screens turn with the phone again.
    unawaited(SystemChrome.setPreferredOrientations(const []));
    _controller.dispose();
    super.dispose();
  }

  /// Whether the phone is held sideways.
  bool get _isWide {
    final size = MediaQuery.sizeOf(context);
    return size.width > size.height;
  }

  CodeViewController _newController() => CodeViewController(
    zoom: ref.read(zoomProvider),
    onZoom: ref.read(zoomProvider.notifier).choose,
  );

  void _open(String path) {
    final old = _controller;
    setState(() {
      _path = path;
      _target = null;
      _openAt = null;
      _controller = _newController();
    });
    // The view of the old file uses it until the end of this frame.
    WidgetsBinding.instance.addPostFrameCallback((_) => old.dispose());
  }

  void _turn({required bool toWide}) => unawaited(
    SystemChrome.setPreferredOrientations(
      toWide
          ? const [
              DeviceOrientation.landscapeLeft,
              DeviceOrientation.landscapeRight,
            ]
          : const [DeviceOrientation.portraitUp],
    ),
  );

  void _choose(
    FileLayout layout, {
    required bool isSvg,
    required bool isWide,
  }) => setState(() {
    final isDiff =
        layout == FileLayout.unified || layout == FileLayout.sideBySide;
    final instead = isDiff ? null : layout;
    isSvg ? _svgChoice = (insteadOfDiff: instead) : _insteadOfDiff = instead;
    if (isDiff && isWide) _unifiedWhenWide = layout == FileLayout.unified;
  });

  FileLayout? _insteadOfDiffFor(ChangedFile? file) {
    if (file == null || !file.isSvg) return _insteadOfDiff;
    if (_svgChoice case (:final insteadOfDiff)) return insteadOfDiff;
    // Comments show only in the code.
    return _openAt == null ? FileLayout.preview : null;
  }

  @override
  Widget build(BuildContext context) {
    final id = widget.id;
    final loadedPullRequest = ref.watch(pullRequestProvider(id));
    final loadedFiles = ref.watch(changedFilesProvider(id));
    final revision = loadedPullRequest.value?.revision;
    // In the same order as in the file tree.
    final files = [
      for (final row in buildFileTree(loadedFiles.value ?? const []))
        if (row is FileRow) row.file,
    ];
    final index = files.indexWhere((file) => file.path == _path);
    final file = index < 0 ? null : files[index];
    final isWide = _isWide;

    final Object? error;
    if (loadedPullRequest.hasFailed && revision == null) {
      error = loadedPullRequest.error;
    } else if (loadedFiles.hasFailed && !loadedFiles.hasValue) {
      error = loadedFiles.error;
    } else if (loadedFiles.hasValue && !loadedFiles.isLoading && file == null) {
      error = const GitException(GitFailure.notFound);
    } else {
      error = null;
    }

    // A new or deleted file has nothing to compare, and a deleted file is
    // complete in its diff.
    final hasText = file != null && !file.isBinary && !file.isPhoto;
    final layouts = [
      if (hasText) ...[
        if (isWide && file.hasBothVersions) FileLayout.sideBySide,
        FileLayout.unified,
        if (file.change != FileChange.deleted) FileLayout.full,
        if (file.isSvg || file.isMarkdown) FileLayout.preview,
      ],
    ];
    final insteadOfDiff = _insteadOfDiffFor(file);
    final layout = insteadOfDiff != null && layouts.contains(insteadOfDiff)
        ? insteadOfDiff
        : layouts.contains(FileLayout.sideBySide) && !_unifiedWhenWide
        ? FileLayout.sideBySide
        : FileLayout.unified;
    final topInset = Toolbar.rowHeight * (isWide || file == null ? 1 : 2);
    final hasFileBar = file != null && !isWide && _target == null;

    return ToolbarScreen(
      backgroundColor: context.colors.surface,
      // Writing on a phone held sideways needs the room.
      toolbar:
          MediaQuery.viewInsetsOf(context).bottom > 0 &&
              DarkHeader.isCompact(context)
          ? null
          : _toolbar(files, index, layouts, layout, isWide: isWide),
      bottomBar: switch (_target) {
        final target? when file != null => CommentComposer(
          id,
          target: target,
          onClose: () => setState(() => _target = null),
        ),
        _ => null,
      },
      child: SafeArea(
        top: false,
        child: ClipRect(
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (error != null)
                LoadError(
                  error: error,
                  onRetry: () => ref
                    ..invalidate(pullRequestProvider(id))
                    ..invalidate(changedFilesProvider(id)),
                )
              else if (file == null || revision == null)
                const Center(child: CircularProgressIndicator())
              else
                FileView(
                  (revision: revision, file: file),
                  key: ValueKey(file.path),
                  layout: layout,
                  controller: _controller,
                  topInset: topInset,
                  bottomInset: hasFileBar ? _FileBar.height : 0,
                  target: _target,
                  onTarget: (target) => setState(() => _target = target),
                  openAt: _openAt,
                ),
              if (hasFileBar)
                Align(
                  alignment: Alignment.bottomCenter,
                  child: SlidingBar(
                    changes: _controller,
                    isVisible: () => _controller.toolbarVisible,
                    edge: AxisDirection.down,
                    child: _FileBar(files: files, index: index, onOpen: _open),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _toolbar(
    List<ChangedFile> files,
    int index,
    List<FileLayout> layouts,
    FileLayout layout, {
    required bool isWide,
  }) {
    final file = index < 0 ? null : files[index];
    final turn = ToolbarButton(
      icon: isWide ? Icons.stay_current_portrait : Icons.stay_current_landscape,
      tooltip: isWide ? 'Turn to portrait' : 'Turn to landscape',
      onPressed: () => _turn(toWide: !isWide),
    );
    if (file == null) {
      return CodeToolbar(
        title: _path.split('/').last,
        controller: _controller,
        lastAction: turn,
      );
    }
    final reviewedButton = _ReviewedButton(widget.id, file, isCompact: isWide);
    final isTight = MediaQuery.sizeOf(context).width < 760;
    final isDiff =
        layout == FileLayout.unified || layout == FileLayout.sideBySide;
    final hasCode = layouts.isNotEmpty && layout != FileLayout.preview;
    final layoutTabs = layouts.length < 2
        ? null
        : ToolbarTabs(
            [
              for (final layout in layouts)
                switch (layout) {
                  FileLayout.sideBySide => isTight ? 'Split' : 'Side by side',
                  FileLayout.unified => isWide ? 'Unified' : 'Diff',
                  FileLayout.full =>
                    isTight && (isWide || layouts.length > 2)
                        ? 'Full'
                        : 'Full file',
                  FileLayout.preview => file.isSvg ? 'Image' : 'Preview',
                },
            ],
            selected: layouts.indexOf(layout),
            fillsRow: !isWide,
            isTight: isTight,
            onSelected: (index) =>
                _choose(layouts[index], isSvg: file.isSvg, isWide: isWide),
          );
    return CodeToolbar(
      title: file.name,
      subtitle: _Subtitle(
        file,
        hasConflict: file.isIn(
          ref.watch(conflictingFilesProvider(widget.id)).current ?? const {},
        ),
      ),
      controller: _controller,
      canZoom: hasCode,
      actions: [
        // Only a diff with both versions leaves out unchanged lines.
        if (hasCode &&
            isDiff &&
            file.hasBothVersions &&
            file.lines != (added: 0, removed: 0))
          const _AllLinesButton(),
        // Side by side, lines always wrap.
        if (hasCode && layout != FileLayout.sideBySide) const _WrapButton(),
        if (isWide) ...[
          ?layoutTabs,
          ..._fileButtons(files, index, _open, color: AppColors.onBar),
          reviewedButton,
        ],
      ],
      lastAction: turn,
      secondRow: isWide
          ? null
          : Row(
              spacing: 12,
              children: [
                Expanded(child: layoutTabs ?? const SizedBox()),
                reviewedButton,
              ],
            ),
    );
  }
}

/// Arrows to the previous and the next file.
List<Widget> _fileButtons(
  List<ChangedFile> files,
  int index,
  ValueChanged<String> onOpen, {
  required Color color,
}) => [
  ToolbarButton(
    icon: Icons.chevron_left,
    tooltip: 'Previous file',
    color: color,
    onPressed: index > 0 ? () => onOpen(files[index - 1].path) : null,
  ),
  ToolbarButton(
    icon: Icons.chevron_right,
    tooltip: 'Next file',
    color: color,
    onPressed: index < files.length - 1
        ? () => onOpen(files[index + 1].path)
        : null,
  ),
];

/// Moves between files, at the bottom of a phone held upright.
class _FileBar extends StatelessWidget {
  const _FileBar({
    required this.files,
    required this.index,
    required this.onOpen,
  });

  static const height = 44.0;

  final List<ChangedFile> files;
  final int index;
  final ValueChanged<String> onOpen;

  @override
  Widget build(BuildContext context) {
    final [previous, next] = _fileButtons(
      files,
      index,
      onOpen,
      color: context.colors.ink,
    );
    return Material(
      color: context.colors.surface,
      shape: Border(top: BorderSide(color: context.colors.divider)),
      child: SizedBox(
        height: height,
        child: Row(
          children: [
            const SizedBox(width: 8),
            previous,
            Expanded(
              child: TextButton(
                style: TextButton.styleFrom(
                  foregroundColor: context.colors.link,
                ),
                onPressed: () => Navigator.maybePop(context),
                child: Text(
                  'File ${index + 1} of ${files.length}',
                  maxLines: 1,
                  textScaler: MediaQuery.textScalerOf(
                    context,
                  ).clamp(maxScaleFactor: 1.4),
                ),
              ),
            ),
            next,
            const SizedBox(width: 8),
          ],
        ),
      ),
    );
  }
}

/// Whether a file has merge conflicts, its line counts and its folder. Below
/// its name.
class _Subtitle extends StatelessWidget {
  const _Subtitle(this.file, {required this.hasConflict});

  final ChangedFile file;
  final bool hasConflict;

  @override
  Widget build(BuildContext context) {
    final folder = (file.path.split('/')..removeLast()).join('/');
    final (:added, :removed) = file.lines;
    const code = TextStyle(fontFamily: AppFonts.code);
    return Text.rich(
      TextSpan(
        children: [
          if (hasConflict)
            const TextSpan(
              text: 'Conflict  ',
              style: TextStyle(
                color: AppColors.beak,
                fontWeight: FontWeight.w700,
              ),
            ),
          if (!file.isBinary) ...[
            TextSpan(
              text: '+$added',
              semanticsLabel: '$added lines added,',
              style: code.copyWith(color: AppColors.addedOnBar),
            ),
            TextSpan(
              text: ' −$removed  ',
              semanticsLabel: ' $removed removed ',
              style: code.copyWith(color: AppColors.removedOnBar),
            ),
          ],
          TextSpan(text: folder),
        ],
      ),
    );
  }
}

/// Shows or hides all unchanged lines, in every file.
class _AllLinesButton extends ConsumerWidget {
  const _AllLinesButton();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final showsAll = ref.watch(showsAllLinesProvider);
    return ToolbarButton(
      icon: showsAll ? Icons.unfold_less : Icons.unfold_more,
      tooltip: showsAll ? 'Hide unchanged lines' : 'Show all unchanged lines',
      color: showsAll ? AppColors.beak : AppColors.onBar,
      onPressed: () =>
          ref.read(showsAllLinesProvider.notifier).choose(!showsAll),
    );
  }
}

/// Wraps long lines, or lets them scroll sideways, in every file.
class _WrapButton extends ConsumerWidget {
  const _WrapButton();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final wraps = ref.watch(wrapsLinesProvider);
    return ToolbarButton(
      icon: Icons.wrap_text,
      tooltip: wraps ? 'Do not wrap long lines' : 'Wrap long lines',
      color: wraps ? AppColors.beak : AppColors.onBar,
      onPressed: () => ref.read(wrapsLinesProvider.notifier).choose(!wraps),
    );
  }
}

/// Marks the file as reviewed, or removes the mark.
class _ReviewedButton extends ConsumerWidget {
  const _ReviewedButton(this.id, this.file, {required this.isCompact});

  final PullRequestId id;
  final ChangedFile file;

  /// Only the icon.
  final bool isCompact;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final provider = reviewedFilesProvider(id);
    final marks = ref.watch(provider);
    final isReviewed = marks.current?.contains(file) ?? false;
    final onPressed = marks.hasFailed
        ? () => refreshOrTell(context, () => ref.refresh(provider.future))
        : marks.hasValue
        ? () => toggleReviewed(context, ref, id, file)
        : null;
    final icon = isReviewed ? Icons.check_circle : Icons.check_circle_outline;
    if (isCompact) {
      return ToolbarButton(
        icon: icon,
        tooltip: isReviewed ? 'Reviewed' : 'Mark reviewed',
        onPressed: onPressed,
        color: isReviewed ? AppColors.addedOnBar : AppColors.onBar,
      );
    }
    return OutlinedButton.icon(
      onPressed: onPressed,
      icon: Icon(icon, size: 18),
      label: Text(isReviewed ? 'Reviewed' : 'Mark reviewed'),
      style: OutlinedButton.styleFrom(
        foregroundColor: isReviewed ? AppColors.onBright : AppColors.onBar,
        disabledForegroundColor: AppColors.onBarMuted,
        backgroundColor: isReviewed ? AppColors.addedOnBar : null,
        side: BorderSide(
          color: isReviewed ? AppColors.addedOnBar : context.colors.outline,
        ),
        // The same for both labels.
        fixedSize: const Size.fromHeight(32),
        minimumSize: const Size(148, 32),
        padding: const EdgeInsets.symmetric(horizontal: 10),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        textStyle: const TextStyle(
          fontFamily: AppFonts.ui,
          fontSize: 13,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}
