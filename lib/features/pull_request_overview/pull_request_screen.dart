import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/router.dart';
import '../../app/theme.dart';
import '../../app/widgets/dark_header.dart';
import '../../app/widgets/load_error.dart';
import '../../app/widgets/toolbar.dart';
import '../../core/models.dart';
import '../../git_providers/providers.dart';
import '../code_viewer/viewer_settings.dart';
import '../comments/comment_composer.dart';
import '../comments/comment_threads.dart';
import '../comments/comments.dart';
import '../comments/comments_view.dart';
import '../file_tree/file_tree_view.dart';
import '../review_actions/review_actions.dart';
import '../review_actions/review_bar.dart';
import 'overview_view.dart';

/// One pull request, with its Overview, Files and Comments tabs.
class PullRequestScreen extends ConsumerStatefulWidget {
  const PullRequestScreen(this.id, {super.key});

  final PullRequestId id;

  @override
  ConsumerState<PullRequestScreen> createState() => _PullRequestScreenState();
}

class _PullRequestScreenState extends ConsumerState<PullRequestScreen> {
  int _tab = 0;

  /// Its comments load a diff for every file they are on.
  bool _hasOpenedComments = false;

  /// What the user is writing in the Comments tab.
  CommentTarget _target = onPullRequest;

  final _showsBars = ValueNotifier(true);
  final _barScroll = BarScroll();
  ScrollDirection _direction = ScrollDirection.idle;

  @override
  void initState() {
    super.initState();
    // Loads them from the phone before a file opens.
    ref
      ..read(showsAllLinesProvider)
      ..read(splitProvider)
      ..read(imageSplitProvider)
      ..read(wrapsLinesProvider)
      ..read(zoomProvider);
  }

  @override
  void dispose() {
    _showsBars.dispose();
    super.dispose();
  }

  void _choose(int tab) {
    // Closes the keyboard of the file search.
    FocusManager.instance.primaryFocus?.unfocus();
    _barScroll.reset();
    setState(() {
      _tab = tab;
      if (tab == 2) _hasOpenedComments = true;
    });
  }

  /// Like in the code viewer, the bars hide while scrolling down. They return
  /// on scrolling up and at both ends.
  void _onScroll(ScrollMetrics metrics, double topInset) {
    // The layout can end a scroll. It is too late then to build the bars, and
    // it also reports the new size a moment later.
    if (metrics.axis != Axis.vertical ||
        SchedulerBinding.instance.schedulerPhase ==
            SchedulerPhase.persistentCallbacks) {
      return;
    }
    _showsBars.value = _barScroll.showsBars(
      nowShown: _showsBars.value,
      offset: metrics.pixels,
      start: topInset,
      end: metrics.maxScrollExtent,
      byReader: _direction != ScrollDirection.idle,
    );
  }

  @override
  Widget build(BuildContext context) {
    final provider = pullRequestProvider(widget.id);
    final loaded = ref.watch(provider);
    final pullRequest = ref.watch(shownPullRequestProvider(widget.id));
    final isOpen = pullRequest?.state == PullRequestState.open;
    final threads = ref.watch(threadsProvider(widget.id));
    final commentCount = threads == null
        ? pullRequest?.commentCount
        : countComments(threads);
    final fileCount = ref.watch(changedFilesProvider(widget.id)).value?.length;
    final size = MediaQuery.sizeOf(context);
    final isWide = size.width > size.height;
    final isTyping = MediaQuery.viewInsetsOf(context).bottom > 0;
    // Writing on a phone held sideways needs the room.
    final hasToolbar = !isTyping || !DarkHeader.isCompact(context);
    final topInset = !hasToolbar
        ? 0.0
        : isWide
        ? Toolbar.rowHeight
        : Toolbar.rowHeight * 2;
    final tabs = ToolbarTabs(
      [
        'Overview',
        fileCount == null ? 'Files' : 'Files $fileCount',
        commentCount == null ? 'Comments' : 'Comments $commentCount',
      ],
      selected: _tab,
      fillsRow: !isWide,
      onSelected: _choose,
    );
    final label = widget.id.label;
    // The overview starts with the full title.
    final title = _tab == 0 ? null : pullRequest?.title;
    return ToolbarScreen(
      backgroundColor: context.colors.ground,
      toolbar: !hasToolbar
          ? null
          : SlidingBar(
              changes: _showsBars,
              isVisible: () => _showsBars.value,
              child: Toolbar(
                title: title ?? label,
                subtitle: title == null ? null : Text(label),
                actions: [
                  if (isOpen)
                    ToolbarButton(
                      icon: Icons.edit_outlined,
                      tooltip: 'Edit title and description',
                      onPressed: () =>
                          unawaited(context.push(editPath(widget.id))),
                    ),
                  if (isWide)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      child: tabs,
                    ),
                ],
                secondRow: isWide ? null : tabs,
              ),
            ),
      bottomBar: switch (_tab) {
        0 when isOpen => ReviewBar(pullRequest!),
        2 when threads != null => CommentComposer(
          widget.id,
          target: _target,
          onClose: () => setState(() => _target = onPullRequest),
        ),
        _ => null,
      },
      // Keeps clear of a camera beside the screen. The lists themselves keep
      // clear of the bottom edge.
      child: SafeArea(
        top: false,
        bottom: false,
        child: IndexedStack(
          index: _tab,
          sizing: StackFit.expand,
          children: [
            _listen(
              tab: 0,
              topInset: topInset,
              child: pullRequest != null
                  ? OverviewView(pullRequest, topInset: topInset)
                  : loaded.hasFailed
                  ? LoadError(
                      error: loaded.error!,
                      onRetry: () => ref.invalidate(provider),
                    )
                  : const Center(child: CircularProgressIndicator()),
            ),
            _listen(
              tab: 1,
              topInset: topInset + FileTreeView.searchHeight(context),
              child: Material(
                color: context.colors.surface,
                child: FileTreeView(
                  widget.id,
                  topInset: topInset,
                  showsBars: _showsBars,
                ),
              ),
            ),
            _listen(
              tab: 2,
              topInset: topInset,
              child: !_hasOpenedComments
                  ? const SizedBox()
                  : CommentsView(
                      widget.id,
                      topInset: topInset,
                      target: _target,
                      onTarget: (target) => setState(() => _target = target),
                    ),
            ),
          ],
        ),
      ),
    );
  }

  /// Lets scrolling in [child] move the bars while its [tab] is open. Its
  /// content starts [topInset] below the top.
  Widget _listen({
    required int tab,
    required double topInset,
    required Widget child,
  }) => NotificationListener<Notification>(
    onNotification: (notification) {
      if (tab != _tab) return false;
      switch (notification) {
        case UserScrollNotification(:final metrics, :final direction):
          if (metrics.axis == Axis.vertical) _direction = direction;
          _onScroll(metrics, topInset);
        case ScrollUpdateNotification(:final metrics) ||
            ScrollMetricsNotification(:final metrics):
          _onScroll(metrics, topInset);
      }
      return false;
    },
    child: child,
  );
}
