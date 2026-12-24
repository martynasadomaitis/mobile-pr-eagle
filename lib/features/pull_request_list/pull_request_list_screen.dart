import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/router.dart';
import '../../app/theme.dart';
import '../../app/widgets/avatar.dart';
import '../../app/widgets/change_counts.dart';
import '../../app/widgets/dark_header.dart';
import '../../app/widgets/ends.dart';
import '../../app/widgets/load_error.dart';
import '../../core/age.dart';
import '../../core/models.dart';
import '../../git_providers/demo/demo_git_provider.dart';
import '../../git_providers/git_provider.dart';
import '../../git_providers/providers.dart';
import '../demo_provider/demo_menu.dart';
import 'pull_request_status.dart';

class PullRequestListScreen extends ConsumerStatefulWidget {
  const PullRequestListScreen({super.key});

  @override
  ConsumerState<PullRequestListScreen> createState() =>
      _PullRequestListScreenState();
}

class _PullRequestListScreenState extends ConsumerState<PullRequestListScreen> {
  var _tab = PullRequestTab.reviewing;

  /// Null while the search field is closed.
  String? _query;

  @override
  Widget build(BuildContext context) => PopScope(
    // The back button closes the search first.
    canPop: _query == null,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop) setState(() => _query = null);
    },
    child: Scaffold(
      backgroundColor: AppColors.surface,
      body: Column(
        children: [
          _Header(
            tab: _tab,
            query: _query,
            onTab: (tab) => setState(() => _tab = tab),
            onQuery: (query) => setState(() => _query = query),
          ),
          Expanded(
            // Keeps clear of a camera beside the screen. The list itself keeps
            // clear of the bottom edge.
            child: SafeArea(
              top: false,
              bottom: false,
              child: MediaQuery.removePadding(
                context: context,
                removeTop: true,
                child: _PullRequests(
                  key: ValueKey(_tab),
                  tab: _tab,
                  query: (_query ?? '').trim().toLowerCase(),
                ),
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

class _Header extends ConsumerWidget {
  const _Header({
    required this.tab,
    required this.query,
    required this.onTab,
    required this.onQuery,
  });

  final PullRequestTab tab;
  final String? query;
  final ValueChanged<PullRequestTab> onTab;
  final ValueChanged<String?> onQuery;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final provider = ref.watch(gitProviderProvider);
    final compact = DarkHeader.isCompact(context);
    final tabs = SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        spacing: 8,
        children: [
          for (final each in PullRequestTab.values)
            _TabPill(
              label: each.label,
              count: ref.watch(pullRequestsProvider(each)).value?.length,
              selected: each == tab,
              onTap: () => onTab(each),
            ),
        ],
      ),
    );
    final buttons = [
      if (provider is DemoGitProvider)
        IconButton(
          icon: const Icon(Icons.bug_report_outlined),
          color: AppColors.surface,
          tooltip: 'Demo options',
          onPressed: () => showDemoMenu(context, provider),
        ),
      IconButton(
        icon: Icon(query == null ? Icons.search : Icons.close),
        color: AppColors.surface,
        tooltip: query == null ? 'Search pull requests' : 'Close search',
        onPressed: () => onQuery(query == null ? '' : null),
      ),
    ];
    return DarkHeader(
      child: Padding(
        padding: EdgeInsets.fromLTRB(20, compact ? 2 : 8, 10, compact ? 2 : 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                if (query != null)
                  Expanded(child: _SearchField(onChanged: onQuery))
                else if (compact)
                  Expanded(child: tabs)
                else ...[
                  const CustomPaint(size: Size.square(22), painter: _Eagle()),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      provider.workspaceLabel,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                ],
                ...buttons,
              ],
            ),
            if (!compact) ...[
              const SizedBox(height: 6),
              const Text(
                'Pull requests',
                style: TextStyle(
                  fontSize: 30,
                  height: 34 / 30,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.6,
                ),
              ),
              const SizedBox(height: 14),
              tabs,
            ],
          ],
        ),
      ),
    );
  }
}

class _TabPill extends StatelessWidget {
  const _TabPill({
    required this.label,
    required this.count,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final int? count;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    selected: selected,
    button: true,
    child: Material(
      color: selected ? AppColors.beak : AppColors.inkRaised,
      shape: const StadiumBorder(),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 44),
          padding: const EdgeInsets.symmetric(horizontal: 14),
          alignment: Alignment.center,
          child: Text(
            count == null ? label : '$label $count',
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w600,
              color: selected ? AppColors.ink : AppColors.surface,
            ),
          ),
        ),
      ),
    ),
  );
}

class _SearchField extends StatelessWidget {
  const _SearchField({required this.onChanged});

  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) => TextField(
    autofocus: true,
    onChanged: onChanged,
    textInputAction: TextInputAction.search,
    cursorColor: AppColors.beak,
    style: const TextStyle(fontSize: 16, color: AppColors.surface),
    decoration: const InputDecoration(
      hintText: 'Title, repository, number or author',
      hintStyle: TextStyle(color: AppColors.onInkMuted),
      border: InputBorder.none,
    ),
  );
}

class _PullRequests extends ConsumerWidget {
  const _PullRequests({super.key, required this.tab, required this.query});

  final PullRequestTab tab;
  final String query;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final loaded = ref.watch(pullRequestsProvider(tab));
    final all = loaded.value;
    if (all == null) {
      return loaded.hasFailed
          ? LoadError(
              error: loaded.error!,
              onRetry: () => ref.invalidate(pullRequestsProvider),
            )
          : const Center(child: CircularProgressIndicator());
    }
    final shown = [
      for (final pullRequest in all)
        if (_matches(pullRequest)) pullRequest,
    ];
    return RefreshIndicator(
      onRefresh: () => refreshOrTell(context, () {
        ref
          ..invalidate(buildsProvider)
          ..invalidate(hasConflictsProvider);
        for (final pullRequest in all) {
          final lines = lineCountsProvider(pullRequest.revision);
          if (ref.read(lines.exists) && ref.read(lines).hasError) {
            ref.invalidate(lines);
          }
        }
        return Future.wait([
          for (final each in {tab, ...PullRequestTab.values})
            ref.refresh(pullRequestsProvider(each).future),
        ]);
      }),
      child: shown.isEmpty
          ? _Empty(query.isEmpty ? _nothing[tab]! : 'No pull requests match.')
          : ListView.builder(
              physics: const AlwaysScrollableScrollPhysics(),
              itemCount: shown.length,
              itemBuilder: (_, i) => _PullRequestRow(shown[i]),
            ),
    );
  }

  static const _nothing = {
    PullRequestTab.reviewing: 'Nothing is waiting for your review.',
    PullRequestTab.mine: 'You have no open pull requests.',
    PullRequestTab.all: 'There are no open pull requests.',
  };

  bool _matches(PullRequest pullRequest) => [
    pullRequest.title,
    pullRequest.id.label,
    pullRequest.author.name,
  ].any((text) => text.toLowerCase().contains(query));
}

/// A message that can still be pulled down to refresh.
class _Empty extends StatelessWidget {
  const _Empty(this.message);

  final String message;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => SingleChildScrollView(
      physics: const AlwaysScrollableScrollPhysics(),
      child: Container(
        constraints: BoxConstraints(minHeight: constraints.maxHeight),
        alignment: Alignment.center,
        padding: const EdgeInsets.all(24),
        child: Text(
          message,
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 16, color: AppColors.mutedInk),
        ),
      ),
    ),
  );
}

class _PullRequestRow extends ConsumerWidget {
  const _PullRequestRow(this.pullRequest);

  final PullRequest pullRequest;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final revision = pullRequest.revision;
    final lines = ref.watch(lineCountsProvider(revision)).value;
    final status = pullRequestStatus(
      pullRequest,
      ref.watch(buildsProvider(revision)).current,
      hasConflicts: () =>
          ref.watch(hasConflictsProvider(pullRequest.id)).current,
    );
    const muted = TextStyle(fontSize: 13, color: AppColors.mutedInk);
    return MergeSemantics(
      child: InkWell(
        onTap: () => context.push(pullRequestPath(pullRequest.id)),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 14),
          margin: const EdgeInsets.symmetric(horizontal: 20),
          decoration: const BoxDecoration(
            border: Border(bottom: BorderSide(color: AppColors.divider)),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 12,
            children: [
              Avatar(pullRequest.author, size: 36),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 5,
                  children: [
                    Text(
                      pullRequest.title,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 16,
                        height: 21 / 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Ends(
                      Text(pullRequest.id.label, style: muted),
                      Text(formatAge(pullRequest.createdOn), style: muted),
                    ),
                    Ends(
                      Text(
                        status.text,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: status.color,
                        ),
                      ),
                      Wrap(
                        spacing: 12,
                        children: [
                          if (lines != null) ChangeCounts(lines),
                          CommentCount(pullRequest.commentCount),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The eagle's head from the design, drawn on a 24 by 24 grid.
class _Eagle extends CustomPainter {
  const _Eagle();

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 24);
    final paint = Paint()..color = AppColors.surface;
    canvas.drawPath(
      Path()
        ..moveTo(3, 13)
        ..cubicTo(3, 7, 8, 3, 14, 4)
        ..relativeCubicTo(4, 0.6, 7, 4, 7, 8)
        ..relativeLineTo(-4, -1.5)
        ..relativeCubicTo(-1, 3, -3, 4, -3, 8.5)
        ..lineTo(6, 19)
        ..relativeCubicTo(-2, -1.5, -3, -3.5, -3, -6)
        ..close(),
      paint,
    );
    canvas.drawPath(
      Path()
        ..moveTo(16, 7.5)
        ..relativeCubicTo(3, 0.3, 5, 2.2, 5, 6)
        ..relativeLineTo(-4.5, -3)
        ..close(),
      paint..color = AppColors.beak,
    );
    canvas.drawCircle(
      const Offset(12.5, 8.5),
      1.2,
      paint..color = AppColors.ink,
    );
  }

  @override
  bool shouldRepaint(_Eagle oldDelegate) => false;
}
