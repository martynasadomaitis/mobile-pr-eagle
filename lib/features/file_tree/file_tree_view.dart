import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/router.dart';
import '../../app/theme.dart';
import '../../app/widgets/change_counts.dart';
import '../../app/widgets/load_error.dart';
import '../../app/widgets/sideways.dart';
import '../../app/widgets/toolbar.dart';
import '../../core/models.dart';
import '../../git_providers/providers.dart';
import '../comments/comment_threads.dart';
import '../comments/comments.dart';
import '../reviewed_files/reviewed_files.dart';
import '../reviewed_files/toggle_reviewed.dart';
import '../review_actions/review_actions.dart';
import 'file_tree.dart';

/// The changed files of a pull request, with search and reviewed checkboxes.
class FileTreeView extends ConsumerStatefulWidget {
  const FileTreeView(
    this.id, {
    super.key,
    required this.topInset,
    required this.showsBars,
  });

  final PullRequestId id;

  /// Empty space above the content, for a toolbar that covers it.
  final double topInset;

  /// Whether the toolbar shows. The search slides away with it.
  final ValueListenable<bool> showsBars;

  /// The height of the search. Known without a layout, because the list has to
  /// leave room for it. Grows with the two lines of text beside it.
  static double searchHeight(BuildContext context) =>
      16 + math.max(40, MediaQuery.textScalerOf(context).scale(13) * 2.6);

  @override
  ConsumerState<FileTreeView> createState() => _FileTreeViewState();
}

class _FileTreeViewState extends ConsumerState<FileTreeView> {
  final _collapsed = <String>{};
  final _scroll = ScrollController();
  final _sideways = ScrollController();
  String _query = '';

  /// How much of each row does not fit, once it has been on screen.
  final _overflows = <_RowKey, double>{};
  double _mostOverflow = 0;
  Object? _measuredFor;
  bool _isUpdating = false;

  @override
  void dispose() {
    _scroll.dispose();
    _sideways.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final provider = changedFilesProvider(widget.id);
    final loaded = ref.watch(provider);
    final files = loaded.value;
    if (files == null) {
      return loaded.hasFailed
          ? LoadError(
              error: loaded.error!,
              onRetry: () => ref
                ..invalidate(pullRequestProvider(widget.id))
                ..invalidate(provider),
            )
          : const Center(child: CircularProgressIndicator());
    }
    final comments = <String, int>{};
    for (final thread
        in ref.watch(threadsProvider(widget.id)) ?? const <CommentThread>[]) {
      final path = thread.place?.path;
      if (path == null) continue;
      comments[path] = (comments[path] ?? 0) + thread.count;
    }
    final marks = reviewedFilesProvider(widget.id);
    final loadedMarks = ref.watch(marks);
    // Null until loaded. A tap before that could remove a mark not shown yet.
    final reviewed = loadedMarks.current;
    final reviewedCount = reviewed == null
        ? 0
        : files.where(reviewed.contains).length;
    final conflicts =
        ref.watch(conflictingFilesProvider(widget.id)).current ??
        const <String>{};
    bool hasConflict(ChangedFile file) =>
        conflicts.contains(file.path) || conflicts.contains(file.oldPath);
    final query = _query.trim().toLowerCase();
    final rows = query.isEmpty
        ? buildFileTree(files, collapsed: _collapsed)
        : [
            for (final row in buildFileTree(files))
              if (row is FileRow && _matches(row.file, query)) row,
          ];
    _RowKey keyOf(TreeRow row) => (
      isMatch: query.isNotEmpty,
      isFolder: row is FolderRow,
      path: switch (row) {
        FolderRow(:final path) => path,
        FileRow(:final file) => file.path,
      },
    );
    // Rows grow with the text size chosen on the phone.
    final rowHeight = math.max(
      28.0,
      MediaQuery.textScalerOf(context).scale(14) * 1.6,
    );
    final topInset = widget.topInset + FileTreeView.searchHeight(context);
    return Stack(
      fit: StackFit.expand,
      children: [
        _withSidewaysScroll(
          rows.map(keyOf),
          RefreshIndicator(
            edgeOffset: topInset,
            onRefresh: () => refreshOrTell(context, () async {
              if (loadedMarks.hasFailed) ref.invalidate(marks);
              ref
                ..invalidate(commentsProvider(widget.id))
                ..invalidate(pullRequestProvider(widget.id));
              final actions = ref.read(
                reviewActionsProvider(widget.id).notifier,
              );
              await ref.read(provider.future);
              actions.seeLatest();
              return null;
            }),
            child: ListView.builder(
              controller: _scroll,
              physics: const AlwaysScrollableScrollPhysics(),
              padding: EdgeInsets.only(
                top: topInset + 4,
                bottom: 16 + MediaQuery.paddingOf(context).bottom,
              ),
              itemExtent: rowHeight,
              itemCount: math.max(1, rows.length),
              itemBuilder: (_, i) {
                if (rows.isEmpty) {
                  return Center(
                    child: Text(
                      query.isEmpty ? 'No changed files.' : 'No files match.',
                    ),
                  );
                }
                return switch (rows[i]) {
                  final FolderRow row => _FolderTile(
                    row,
                    scroll: _sideways,
                    onOverflow: (by) => _onOverflow(keyOf(row), by),
                    isOpen: !_collapsed.contains(row.path),
                    hasConflict: row.files.any(hasConflict),
                    isReviewed: _reviewedOf(row, reviewed),
                    onReviewed: reviewed == null
                        ? null
                        : () => unawaited(
                            toggleFolderReviewed(context, widget.id, row.files),
                          ),
                    onTap: () => setState(() {
                      if (!_collapsed.remove(row.path)) {
                        _collapsed.add(row.path);
                      }
                    }),
                  ),
                  final FileRow row => _FileTile(
                    row.file,
                    scroll: _sideways,
                    onOverflow: (by) => _onOverflow(keyOf(row), by),
                    // Matches appear as a flat list.
                    depth: query.isEmpty ? row.depth : 0,
                    showFolder: query.isNotEmpty,
                    commentCount: comments[row.file.path] ?? 0,
                    hasConflict: hasConflict(row.file),
                    isReviewed: reviewed?.contains(row.file) ?? false,
                    onReviewed: reviewed == null
                        ? null
                        : () =>
                              toggleReviewed(context, ref, widget.id, row.file),
                    onOpen: () => _open(row.file),
                  ),
                };
              },
            ),
          ),
        ),
        Align(
          alignment: Alignment.topCenter,
          child: SlidingBar(
            changes: widget.showsBars,
            isVisible: () => widget.showsBars.value,
            child: Padding(
              padding: EdgeInsets.only(top: widget.topInset),
              child: _Summary(
                files: files,
                reviewed: loadedMarks.hasFailed
                    ? 'Marks not loaded'
                    : '$reviewedCount of ${files.length} reviewed',
                onQuery: _search,
              ),
            ),
          ),
        ),
      ],
    );
  }

  /// Null when only some of its files are reviewed.
  static bool? _reviewedOf(FolderRow folder, ReviewedMarks? marks) {
    if (marks == null || !folder.files.any(marks.contains)) return false;
    return folder.files.every(marks.contains) ? true : null;
  }

  void _search(String query) {
    setState(() => _query = query);
    // The best place to look for matches. It also brings the bars back.
    if (_scroll.hasClients) _scroll.jumpTo(0);
    if (_sideways.hasClients) _sideways.jumpTo(0);
  }

  void _onOverflow(_RowKey row, double overflow) {
    final before = _overflows[row] ?? 0;
    _overflows[row] = overflow;
    final wasLongest = before > 0 && before >= _mostOverflow;
    if (before == overflow || !wasLongest && overflow <= _mostOverflow) return;
    if (_isUpdating) return;
    _isUpdating = true;
    // This comes from the layout, which cannot start another build.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _isUpdating = false;
      if (mounted) setState(() {});
    });
  }

  /// Lets [list] scroll sideways as far as the longest of its [rows] needs. The
  /// list itself stays in place, and its rows move their names.
  Widget _withSidewaysScroll(Iterable<_RowKey> rows, Widget list) =>
      LayoutBuilder(
        builder: (context, box) {
          final width = box.maxWidth;
          final measuredFor = (width, MediaQuery.textScalerOf(context));
          if (measuredFor != _measuredFor) {
            _measuredFor = measuredFor;
            _overflows.clear();
          }
          _mostOverflow = rows.fold(
            0.0,
            (most, row) => math.max(most, _overflows[row] ?? 0),
          );
          return SidewaysScrollbar(
            scroll: _sideways,
            bottomInset: MediaQuery.paddingOf(context).bottom,
            child: SingleChildScrollView(
              controller: _sideways,
              scrollDirection: Axis.horizontal,
              child: SizedBox(
                width: width + _mostOverflow,
                child: StickyLeft(scroll: _sideways, width: width, child: list),
              ),
            ),
          );
        },
      );

  void _open(ChangedFile file) {
    // The keyboard would cover the code, and return after it.
    FocusManager.instance.primaryFocus?.unfocus();
    context.push(filePath(widget.id, file.path));
  }

  bool _matches(ChangedFile file, String query) =>
      file.path.toLowerCase().contains(query) ||
      (file.oldPath?.toLowerCase().contains(query) ?? false);
}

class _Summary extends StatelessWidget {
  const _Summary({
    required this.files,
    required this.reviewed,
    required this.onQuery,
  });

  final List<ChangedFile> files;

  /// How many files are reviewed, in words.
  final String reviewed;
  final ValueChanged<String> onQuery;

  @override
  Widget build(BuildContext context) {
    final border = OutlineInputBorder(
      borderRadius: const BorderRadius.all(Radius.circular(10)),
      borderSide: BorderSide(color: context.colors.outline),
    );
    return Container(
      height: FileTreeView.searchHeight(context),
      color: context.colors.ground,
      padding: const EdgeInsets.symmetric(horizontal: 14),
      child: Row(
        spacing: 12,
        children: [
          Expanded(
            child: TextField(
              onChanged: onQuery,
              textInputAction: TextInputAction.search,
              style: const TextStyle(fontSize: 16),
              decoration: InputDecoration(
                isDense: true,
                filled: true,
                fillColor: context.colors.surface,
                hintText: 'Find a file',
                prefixIcon: const Icon(Icons.search, size: 18),
                prefixIconConstraints: const BoxConstraints(minWidth: 36),
                contentPadding: const EdgeInsets.symmetric(vertical: 8),
                border: border,
                enabledBorder: border,
              ),
            ),
          ),
          Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(reviewed, style: const TextStyle(fontSize: 13)),
              ChangeCounts(totalLines(files)),
            ],
          ),
        ],
      ),
    );
  }
}

/// A row of the tree or of the matches, which show more of the same file.
typedef _RowKey = ({bool isMatch, bool isFolder, String path});

/// Space to the left of a row. Very deep folders stop moving to the right, so
/// that names stay readable.
double _indent(int depth) => 14 + math.min(depth, 8) * 14;

class _FolderTile extends StatelessWidget {
  const _FolderTile(
    this.row, {
    required this.scroll,
    required this.onOverflow,
    required this.isOpen,
    required this.hasConflict,
    required this.isReviewed,
    required this.onReviewed,
    required this.onTap,
  });

  final FolderRow row;
  final ScrollController scroll;
  final ValueChanged<double> onOverflow;
  final bool isOpen;

  /// Whether a file in it has one.
  final bool hasConflict;

  /// Null when only some of its files are.
  final bool? isReviewed;
  final VoidCallback? onReviewed;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => _WithCheckbox(
    name: 'all files in ${row.name}',
    isReviewed: isReviewed,
    onReviewed: onReviewed,
    child: Semantics(
      button: true,
      expanded: isOpen,
      child: InkWell(
        onTap: onTap,
        child: SidewaysPart(
          scroll: scroll,
          onOverflow: onOverflow,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 4,
            children: [
              SizedBox(width: _indent(row.depth) - 4),
              Icon(
                isOpen ? Icons.expand_more : Icons.chevron_right,
                size: 15,
                color: context.colors.mutedInk,
              ),
              Icon(Icons.folder, size: 15, color: context.colors.outline),
              Text(
                row.name,
                maxLines: 1,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: isReviewed ?? false ? context.colors.mutedInk : null,
                ),
              ),
              // The files themselves tell it while they show.
              if (hasConflict && !isOpen) ...const [
                SizedBox(width: 3),
                _ConflictBadge('Merge conflicts'),
              ],
              const SizedBox(width: 10),
            ],
          ),
        ),
      ),
    ),
  );
}

/// A row with a checkbox at the right that tells whether it is reviewed.
class _WithCheckbox extends StatelessWidget {
  const _WithCheckbox({
    required this.name,
    required this.isReviewed,
    required this.onReviewed,
    required this.child,
  });

  /// Of what is reviewed, for a screen reader.
  final String name;

  /// Null for something in between.
  final bool? isReviewed;
  final VoidCallback? onReviewed;
  final Widget child;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(right: 4),
    child: Row(
      children: [
        Expanded(child: child),
        SizedBox(
          width: 40,
          // Its own target for a screen reader, apart from the row.
          child: Semantics(
            container: true,
            child: Checkbox(
              tristate: true,
              value: isReviewed,
              onChanged: onReviewed == null ? null : (_) => onReviewed!(),
              semanticLabel: 'Reviewed $name',
              activeColor: context.colors.ink,
              checkColor: context.colors.surface,
              materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
              visualDensity: VisualDensity.compact,
            ),
          ),
        ),
      ],
    ),
  );
}

class _FileTile extends StatelessWidget {
  const _FileTile(
    this.file, {
    required this.scroll,
    required this.onOverflow,
    required this.depth,
    required this.showFolder,
    required this.commentCount,
    required this.hasConflict,
    required this.isReviewed,
    required this.onReviewed,
    required this.onOpen,
  });

  final ChangedFile file;
  final ScrollController scroll;
  final ValueChanged<double> onOverflow;
  final int depth;
  final bool showFolder;
  final int commentCount;
  final bool hasConflict;
  final bool isReviewed;
  final VoidCallback? onReviewed;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) => _WithCheckbox(
    name: file.name,
    isReviewed: isReviewed,
    onReviewed: onReviewed,
    child: MergeSemantics(
      child: Semantics(
        button: true,
        child: InkWell(onTap: onOpen, child: _content(context)),
      ),
    ),
  );

  Widget _content(BuildContext context) => Row(
    spacing: 7,
    children: [
      Expanded(
        child: SidewaysPart(
          scroll: scroll,
          onOverflow: onOverflow,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 7,
            children: [
              SizedBox(width: _indent(depth) - 3),
              hasConflict
                  ? _ConflictBadge('Merge conflict, ${file.change.name}')
                  : _ChangeBadge(file.change),
              _name(context),
            ],
          ),
        ),
      ),
      // Stays in view. Shrinks when it would leave no room for the name.
      ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: MediaQuery.sizeOf(context).width * 0.4,
        ),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Row(
            spacing: 7,
            children: [
              if (commentCount > 0) CommentCount(commentCount),
              if (file.isBinary)
                Text(
                  'binary',
                  style: TextStyle(
                    fontSize: 12,
                    color: context.colors.mutedInk,
                  ),
                )
              else
                ChangeCounts(file.lines),
            ],
          ),
        ),
      ),
    ],
  );

  Widget _name(BuildContext context) {
    final folder = file.path.split('/')..removeLast();
    final note = [
      if (showFolder && folder.isNotEmpty) folder.join('/'),
      if (file.oldPath case final old?) 'was $old',
    ].join(' · ');
    return Text.rich(
      TextSpan(
        children: [
          TextSpan(
            text: file.name,
            style: TextStyle(
              color: isReviewed ? context.colors.mutedInk : context.colors.ink,
              decoration: file.change == FileChange.deleted
                  ? TextDecoration.lineThrough
                  : null,
            ),
          ),
          if (note.isNotEmpty)
            TextSpan(
              text: '  $note',
              style: TextStyle(fontSize: 12, color: context.colors.mutedInk),
            ),
        ],
      ),
      maxLines: 1,
      style: const TextStyle(fontSize: 14),
    );
  }
}

class _ChangeBadge extends StatelessWidget {
  const _ChangeBadge(this.change);

  final FileChange change;

  @override
  Widget build(BuildContext context) {
    final (letter, label, ground, ink) = switch (change) {
      FileChange.added => (
        'A',
        'Added',
        context.colors.addedGround,
        context.colors.added,
      ),
      FileChange.modified => (
        'M',
        'Modified',
        context.colors.modifiedGround,
        context.colors.modified,
      ),
      FileChange.deleted => (
        'D',
        'Deleted',
        context.colors.removedGround,
        context.colors.removed,
      ),
      FileChange.renamed => (
        'R',
        'Renamed',
        context.colors.renamedGround,
        context.colors.link,
      ),
    };
    return _Badge(letter, label: label, ground: ground, ink: ink);
  }
}

/// Takes the place of the change, in a yellow that nothing else in the tree has.
class _ConflictBadge extends StatelessWidget {
  const _ConflictBadge(this.label);

  final String label;

  @override
  Widget build(BuildContext context) => _Badge(
    'C',
    label: label,
    ground: AppColors.beak,
    ink: AppColors.onBright,
  );
}

class _Badge extends StatelessWidget {
  const _Badge(
    this.letter, {
    required this.label,
    required this.ground,
    required this.ink,
  });

  final String letter;

  /// What a screen reader says.
  final String label;
  final Color ground;
  final Color ink;

  @override
  Widget build(BuildContext context) => Container(
    width: 16,
    height: 16,
    alignment: Alignment.center,
    decoration: BoxDecoration(
      color: ground,
      borderRadius: BorderRadius.circular(4),
    ),
    child: Text(
      letter,
      semanticsLabel: label,
      textScaler: TextScaler.noScaling,
      style: TextStyle(
        fontFamily: AppFonts.code,
        fontSize: 11,
        height: 1,
        fontWeight: FontWeight.w700,
        color: ink,
      ),
    ),
  );
}
