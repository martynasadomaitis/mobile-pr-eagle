import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/router.dart';
import '../../app/theme.dart';
import '../../app/widgets/load_error.dart';
import '../../app/widgets/scroll_to_show.dart';
import '../../core/diff.dart';
import '../../core/models.dart';
import '../../git_providers/providers.dart';
import '../code_viewer/file_view.dart';
import '../file_tree/file_tree.dart';
import 'comment_thread_view.dart';
import 'comment_threads.dart';
import 'comments.dart';

/// All comments of a pull request, by file and line. The ones on the pull
/// request as a whole come last, next to where a new one is written.
class CommentsView extends ConsumerStatefulWidget {
  const CommentsView(
    this.id, {
    super.key,
    required this.topInset,
    required this.target,
    required this.onTarget,
  });

  final PullRequestId id;

  /// Empty space above the content, for a toolbar that covers it.
  final double topInset;

  /// What the user is writing now.
  final CommentTarget target;

  /// Called when the user wants to write something.
  final ValueChanged<CommentTarget> onTarget;

  @override
  ConsumerState<CommentsView> createState() => _CommentsViewState();
}

class _CommentsViewState extends ConsumerState<CommentsView> {
  final _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  /// Marks the comment that the user changes, or the thread that they answer.
  final _targetKey = GlobalKey();
  bool _isShowingTarget = false;
  double _height = 0;

  @override
  void didUpdateWidget(CommentsView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.target != widget.target) _showTarget();
  }

  /// Keeps what the user writes about above the keyboard.
  void _showTarget() {
    // Twice after the same layout would scroll twice as far.
    if (_isShowingTarget) return;
    _isShowingTarget = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _isShowingTarget = false;
      if (mounted) _scrollToTarget();
    });
  }

  void _scrollToTarget() {
    if (!_scroll.hasClients) return;
    final list = _scroll.position.context.storageContext.findRenderObject();
    final target = _targetKey.currentContext?.findRenderObject();
    if (target is! RenderBox || list is! RenderBox) return;
    final top = target.localToGlobal(Offset.zero, ancestor: list).dy;
    final by = scrollToShow(
      top,
      top + target.size.height,
      from: widget.topInset,
      to: list.size.height,
    );
    final end = _scroll.position.maxScrollExtent;
    if (by.abs() > 1) _scroll.jumpTo((_scroll.offset + by).clamp(0.0, end));
  }

  /// Shows a comment that was just written, at the end.
  void _scrollToEnd() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      final end = _scroll.position.maxScrollExtent;
      if ((end - _scroll.offset).abs() < 1) return;
      _scroll.jumpTo(end);
      // How long the list is becomes known on the way.
      _scrollToEnd();
    });
  }

  @override
  Widget build(BuildContext context) {
    final id = widget.id;
    final comments = commentsProvider(id);
    ref.listen(threadsProvider(id), (before, now) {
      final last = now?.lastOrNull;
      if (last?.first.pending?.kind == PendingKind.add &&
          last!.place == null &&
          last.id != before?.lastOrNull?.id) {
        _scrollToEnd();
      }
    });
    final loaded = ref.watch(comments);
    final threads = ref.watch(threadsProvider(id));
    if (threads == null) {
      return loaded.hasFailed
          ? LoadError(
              error: loaded.error!,
              onRetry: () => ref.invalidate(comments),
            )
          : const Center(child: CircularProgressIndicator());
    }
    final changedFiles = changedFilesProvider(id);
    final loadedFiles = ref.watch(changedFiles);
    final files = {
      for (final row in buildFileTree(loadedFiles.value ?? const []))
        if (row is FileRow) row.file.path: row.file,
    };
    final sorted = _sort(threads, files.keys.toList());
    return RefreshIndicator(
      edgeOffset: widget.topInset,
      onRefresh: () => refreshOrTell(context, () {
        if (loadedFiles.hasFailed) {
          ref
            ..invalidate(pullRequestProvider(id))
            ..invalidate(changedFiles);
        }
        return ref.refresh(comments.future);
      }),
      child: LayoutBuilder(
        builder: (context, box) {
          // The keyboard takes away room at the bottom.
          if (box.maxHeight < _height) _showTarget();
          _height = box.maxHeight;
          return ListView.builder(
            controller: _scroll,
            physics: const AlwaysScrollableScrollPhysics(),
            padding: EdgeInsets.only(top: widget.topInset),
            itemCount: sorted.isEmpty ? 1 : sorted.length,
            itemBuilder: (context, index) {
              if (sorted.isEmpty) {
                return Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 24,
                    vertical: 48,
                  ),
                  child: Text(
                    'No comments yet. To comment on code, open a file and tap a '
                    'line number.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 16,
                      height: 1.4,
                      color: context.colors.mutedInk,
                    ),
                  ),
                );
              }
              final thread = sorted[index];
              final file = files[thread.place?.path];
              final lines = thread.isOutdated ? null : thread.place?.lines;
              return Container(
                key: widget.target.replyTo?.id == thread.id
                    ? _targetKey
                    : ValueKey(thread.id),
                color: context.colors.surface,
                margin: const EdgeInsets.only(bottom: 6),
                padding: const EdgeInsets.fromLTRB(14, 2, 7, 4),
                child: CommentThreadView(
                  id,
                  thread,
                  target: widget.target,
                  editedKey: _targetKey,
                  onTarget: widget.onTarget,
                  header: _Place(
                    id,
                    thread,
                    file,
                    isOutdated:
                        thread.isOutdated ||
                        loadedFiles.hasValue && file == null,
                  ),
                  code: file == null || lines == null
                      ? null
                      : _CommentedLine(id, file, lines),
                ),
              );
            },
          );
        },
      ),
    );
  }

  /// In the order of the file tree, and then by line. Outdated comments come
  /// after the others of their file.
  static List<CommentThread> _sort(
    List<CommentThread> threads,
    List<String> paths,
  ) {
    final order = {for (final (index, path) in paths.indexed) path: index};
    int compare(CommentThread a, CommentThread b) {
      final one = a.place, other = b.place;
      if (one == null || other == null) {
        return (one == null ? 1 : 0) - (other == null ? 1 : 0);
      }
      final byFile = (order[one.path] ?? order.length).compareTo(
        order[other.path] ?? order.length,
      );
      if (byFile != 0) return byFile;
      if (one.path != other.path) return one.path.compareTo(other.path);
      if (a.isOutdated != b.isOutdated) return a.isOutdated ? 1 : -1;
      return (one.lines?.last ?? 0).compareTo(other.lines?.last ?? 0);
    }

    // Equal ones stay in the order of their time.
    final indexed = threads.indexed.toList()
      ..sort((a, b) {
        final result = compare(a.$2, b.$2);
        return result != 0 ? result : a.$1.compareTo(b.$1);
      });
    return [for (final (_, thread) in indexed) thread];
  }
}

/// Where a thread belongs. Opens the file there.
class _Place extends StatelessWidget {
  const _Place(this.id, this.thread, this.file, {required this.isOutdated});

  final PullRequestId id;
  final CommentThread thread;

  /// Null until the files have loaded, and when the pull request does not change
  /// that one any more.
  final ChangedFile? file;
  final bool isOutdated;

  static const _style = TextStyle(fontSize: 13, fontWeight: FontWeight.w600);

  @override
  Widget build(BuildContext context) {
    final place = thread.place;
    if (place == null) return const Text('General comment', style: _style);
    final (:path, :lines) = place;
    final file = this.file;
    final numbers = switch (lines) {
      null => '',
      (:final first, :final last, side: _) when first == last => ':$last',
      (:final first, :final last, side: _) => ':$first–$last',
    };
    final name = '${path.split('/').last}$numbers';
    if (file == null || isOutdated) {
      return Text(
        isOutdated ? '$name · Outdated' : name,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: _style.copyWith(color: context.colors.mutedInk),
      );
    }
    return InkWell(
      onTap: () =>
          unawaited(context.push(filePath(id, path, thread: thread.id))),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Text(
          name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: _style.copyWith(color: context.colors.link),
        ),
      ),
    );
  }
}

/// The last line of code that a comment is about.
class _CommentedLine extends ConsumerWidget {
  const _CommentedLine(this.id, this.file, this.lines);

  final PullRequestId id;
  final ChangedFile file;
  final FileLines lines;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final revision = ref.watch(pullRequestProvider(id)).value?.revision;
    final (:added, :removed) = file.lines;
    if (revision == null || added + removed > FileView.mostChangedLines) {
      return const SizedBox.shrink();
    }
    final loaded = ref.watch(
      fileDiffProvider((revision: revision, file: file)),
    );
    final line = loaded.value?.blocks
        .expand((block) => block.lines)
        .where(
          (line) =>
              lines.last ==
              (lines.side == FileSide.old ? line.oldNumber : line.newNumber),
        )
        .firstOrNull;
    // Keeps its place while loading. Lines far from a change are not in a diff.
    if (line == null && !loaded.isLoading) return const SizedBox.shrink();
    return Container(
      margin: const EdgeInsets.only(right: 7, bottom: 2),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
      color: switch (line?.kind) {
        LineKind.added => context.colors.addedGround,
        LineKind.removed => context.colors.removedGround,
        _ => context.colors.ground,
      },
      child: Text(
        line?.text.trim() ?? '',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(
          fontFamily: AppFonts.code,
          fontFeatures: AppFonts.codeFeatures,
          fontSize: 12,
        ),
      ),
    );
  }
}
