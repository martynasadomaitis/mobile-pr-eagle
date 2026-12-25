import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme.dart';
import '../../app/widgets/dark_header.dart';
import '../../app/widgets/load_error.dart';
import '../../app/widgets/toolbar.dart';
import '../../core/models.dart';
import '../../git_providers/providers.dart';
import '../code_viewer/viewer_settings.dart';
import '../file_tree/file_tree_view.dart';
import 'overview_view.dart';

/// One pull request, with its Overview and Files tabs.
class PullRequestScreen extends ConsumerStatefulWidget {
  const PullRequestScreen(this.id, {super.key});

  final PullRequestId id;

  @override
  ConsumerState<PullRequestScreen> createState() => _PullRequestScreenState();
}

class _PullRequestScreenState extends ConsumerState<PullRequestScreen> {
  int _tab = 0;

  final _showsBars = ValueNotifier(true);
  ScrollDirection _direction = ScrollDirection.idle;

  @override
  void initState() {
    super.initState();
    // Loads them from the phone before a file opens.
    ref
      ..read(showsAllLinesProvider)
      ..read(splitProvider);
  }

  @override
  void dispose() {
    _showsBars.dispose();
    super.dispose();
  }

  void _choose(int tab) {
    // Closes the keyboard of the file search.
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() => _tab = tab);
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
    if (metrics.pixels <= topInset ||
        metrics.pixels >= metrics.maxScrollExtent - 1) {
      _showsBars.value = true;
    } else if (_direction != ScrollDirection.idle) {
      _showsBars.value = _direction == ScrollDirection.forward;
    }
  }

  @override
  Widget build(BuildContext context) {
    final provider = pullRequestProvider(widget.id);
    final loaded = ref.watch(provider);
    final pullRequest = loaded.value;
    final fileCount = ref.watch(changedFilesProvider(widget.id)).value?.length;
    final size = MediaQuery.sizeOf(context);
    final isWide = size.width > size.height;
    final isTyping = MediaQuery.viewInsetsOf(context).bottom > 0;
    // Searching files on a phone held sideways needs the room.
    final hasToolbar = !isTyping || !DarkHeader.isCompact(context);
    final topInset = !hasToolbar
        ? 0.0
        : isWide
        ? Toolbar.rowHeight
        : Toolbar.rowHeight * 2;
    final tabs = ToolbarTabs(
      ['Overview', fileCount == null ? 'Files' : 'Files $fileCount'],
      selected: _tab,
      fillsRow: !isWide,
      onSelected: _choose,
    );
    final label = widget.id.label;
    // The overview starts with the full title.
    final title = _tab == 0 ? null : pullRequest?.title;
    return ToolbarScreen(
      backgroundColor: AppColors.ground,
      toolbar: !hasToolbar
          ? null
          : SlidingBar(
              changes: _showsBars,
              isVisible: () => _showsBars.value,
              child: Toolbar(
                title: title ?? label,
                subtitle: title == null ? null : Text(label),
                actions: [
                  if (isWide)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      child: tabs,
                    ),
                ],
                secondRow: isWide ? null : tabs,
              ),
            ),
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
                color: AppColors.surface,
                child: FileTreeView(
                  widget.id,
                  topInset: topInset,
                  showsBars: _showsBars,
                ),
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
