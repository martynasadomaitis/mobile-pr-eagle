import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme.dart';
import '../../app/widgets/dark_header.dart';
import '../../app/widgets/load_error.dart';
import '../../core/models.dart';
import '../../git_providers/providers.dart';
import '../file_tree/file_tree_view.dart';
import 'overview_view.dart';
import 'pull_request_title.dart';

/// One pull request, with its Overview and Files tabs.
class PullRequestScreen extends ConsumerStatefulWidget {
  const PullRequestScreen(this.id, {super.key});

  final PullRequestId id;

  @override
  ConsumerState<PullRequestScreen> createState() => _PullRequestScreenState();
}

class _PullRequestScreenState extends ConsumerState<PullRequestScreen> {
  int _tab = 0;

  @override
  Widget build(BuildContext context) {
    final provider = pullRequestProvider(widget.id);
    final loaded = ref.watch(provider);
    final pullRequest = loaded.value;
    final fileCount = ref.watch(changedFilesProvider(widget.id)).value?.length;
    final tabs = ['Overview', fileCount == null ? 'Files' : 'Files $fileCount'];
    final isTyping = MediaQuery.viewInsetsOf(context).bottom > 0;
    return Scaffold(
      body: Column(
        children: [
          DarkHeader(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Searching files on a phone held sideways needs the room.
                  if (!isTyping || !DarkHeader.isCompact(context)) ...[
                    _Title(
                      id: widget.id,
                      pullRequest: pullRequest,
                      compact: _tab != 0 || DarkHeader.isCompact(context),
                      showTitle: _tab != 0,
                    ),
                    Row(
                      children: [
                        for (final (index, label) in tabs.indexed)
                          Expanded(
                            child: _Tab(
                              label: label,
                              selected: index == _tab,
                              onTap: () => setState(() => _tab = index),
                            ),
                          ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ),
          Expanded(
            // Keeps clear of a camera beside the screen. The lists themselves
            // keep clear of the bottom edge.
            child: SafeArea(
              top: false,
              bottom: false,
              child: MediaQuery.removePadding(
                context: context,
                removeTop: true,
                child: IndexedStack(
                  index: _tab,
                  sizing: StackFit.expand,
                  children: [
                    if (pullRequest != null)
                      OverviewView(
                        pullRequest,
                        showTitle: DarkHeader.isCompact(context),
                      )
                    else if (loaded.hasFailed)
                      LoadError(
                        error: loaded.error!,
                        onRetry: () => ref.invalidate(provider),
                      )
                    else
                      const Center(child: CircularProgressIndicator()),
                    Material(
                      color: AppColors.surface,
                      child: FileTreeView(widget.id),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Title extends StatelessWidget {
  const _Title({
    required this.id,
    required this.pullRequest,
    required this.compact,
    required this.showTitle,
  });

  final PullRequestId id;
  final PullRequest? pullRequest;

  /// Only one line, to leave more room for the content.
  final bool compact;

  /// Whether that line is the title rather than the number, which it is when
  /// the content below does not start with the title.
  final bool showTitle;

  @override
  Widget build(BuildContext context) {
    final pullRequest = this.pullRequest;
    final topRow = Row(
      children: [
        IconButton(
          icon: const Icon(Icons.arrow_back),
          color: AppColors.surface,
          tooltip: 'Back to pull requests',
          onPressed: () => Navigator.maybePop(context),
        ),
        Expanded(
          child: compact
              ? Text(
                  showTitle ? pullRequest?.title ?? id.label : id.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                  ),
                )
              : Text(
                  id.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w500,
                    color: AppColors.onInkMuted,
                  ),
                ),
        ),
        // As wide as the back button, to keep the text centred.
        if (!compact) const SizedBox(width: 48),
      ],
    );
    if (compact || pullRequest == null) return topRow;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        topRow,
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 10,
            children: [
              // A very long title scrolls on its own, so that it can be read in
              // full and still leaves room for the content.
              ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: MediaQuery.sizeOf(context).height * 0.3,
                ),
                child: SingleChildScrollView(
                  child: PullRequestTitle(pullRequest.title),
                ),
              ),
              Branches(pullRequest, color: AppColors.onInkMuted),
            ],
          ),
        ),
      ],
    );
  }
}

class _Tab extends StatelessWidget {
  const _Tab({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    selected: selected,
    button: true,
    child: InkWell(
      onTap: onTap,
      child: Container(
        height: DarkHeader.isCompact(context) ? 40 : 48,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          border: Border(
            bottom: BorderSide(
              width: 3,
              color: selected ? AppColors.beak : AppColors.ink,
            ),
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w600,
            color: selected ? AppColors.surface : AppColors.onInkMuted,
          ),
        ),
      ),
    ),
  );
}
