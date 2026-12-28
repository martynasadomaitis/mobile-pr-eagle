import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/router.dart';
import '../../app/stored_choice.dart';
import '../../app/theme.dart';
import '../../app/widgets/avatar.dart';
import '../../app/widgets/change_counts.dart';
import '../../app/widgets/dark_header.dart';
import '../../app/widgets/eagle.dart';
import '../../app/widgets/ends.dart';
import '../../app/widgets/load_error.dart';
import '../../core/age.dart';
import '../../core/models.dart';
import '../../git_providers/demo/demo_git_provider.dart';
import '../../git_providers/git_provider.dart';
import '../../git_providers/providers.dart';
import '../../git_providers/session.dart';
import '../authentication/other_accounts.dart';
import '../demo_provider/demo_menu.dart';
import 'pull_request_status.dart';

/// The tab that shows. The app opens at the last one.
final pullRequestTabProvider =
    NotifierProvider<StoredChoice<PullRequestTab>, PullRequestTab>(
      () => StoredChoice(
        StoredChoiceKey.pullRequestTab,
        PullRequestTab.values,
        PullRequestTab.reviewing,
      ),
    );

class PullRequestListScreen extends ConsumerStatefulWidget {
  const PullRequestListScreen({super.key});

  @override
  ConsumerState<PullRequestListScreen> createState() =>
      _PullRequestListScreenState();
}

class _PullRequestListScreenState extends ConsumerState<PullRequestListScreen> {
  /// Null while the search field is closed.
  String? _query;

  @override
  Widget build(BuildContext context) {
    final tab = ref.watch(pullRequestTabProvider);
    return PopScope(
      // The back button closes the search first.
      canPop: _query == null,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) setState(() => _query = null);
      },
      child: Scaffold(
        backgroundColor: context.colors.surface,
        body: Column(
          children: [
            _Header(
              tab: tab,
              query: _query,
              onTab: ref.read(pullRequestTabProvider.notifier).choose,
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
                    key: ValueKey(tab),
                    tab: tab,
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
        spacing: 6,
        children: [
          for (final each in PullRequestTab.values)
            _TabPill(
              label: each.label,
              count: ref
                  .watch(pullRequestsProvider((from: provider, tab: each)))
                  .value
                  ?.length,
              selected: each == tab,
              onTap: () => onTab(each),
            ),
        ],
      ),
    );
    final Session(:account, :accounts, :isDemo) = ref.watch(sessionProvider);
    final current = isDemo || accounts.all.length < 2 ? null : account;
    final buttons = [
      if (provider is DemoGitProvider)
        IconButton(
          icon: const Icon(Icons.bug_report_outlined),
          color: AppColors.onBar,
          tooltip: 'Demo options',
          onPressed: () => showDemoMenu(context, provider),
        ),
      IconButton(
        icon: Icon(query == null ? Icons.search : Icons.close),
        color: AppColors.onBar,
        tooltip: query == null ? 'Search pull requests' : 'Close search',
        onPressed: () => onQuery(query == null ? '' : null),
      ),
      if (query == null) ...[
        IconButton(
          icon: const Icon(Icons.settings_outlined),
          color: AppColors.onBar,
          tooltip: 'Settings',
          onPressed: () => context.push(settingsPath),
        ),
        IconButton(
          // Tells several accounts apart.
          icon: current == null
              ? const Icon(Icons.account_circle_outlined)
              : AccountAvatar(current, size: 24),
          color: AppColors.onBar,
          // The initials can be the same.
          tooltip: current == null ? 'Account' : 'Account ${current.login}',
          onPressed: () => context.push(accountPath),
        ),
      ],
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
                  const Eagle(size: 22),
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
              Semantics(
                header: true,
                child: const Text(
                  'Pull requests',
                  style: TextStyle(
                    fontSize: 30,
                    height: 34 / 30,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.6,
                  ),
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

class _TabPill extends StatefulWidget {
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
  State<_TabPill> createState() => _TabPillState();
}

class _TabPillState extends State<_TabPill> {
  @override
  void initState() {
    super.initState();
    _show();
  }

  @override
  void didUpdateWidget(_TabPill old) {
    super.didUpdateWidget(old);
    // At other times the user may be scrolling.
    if (!old.selected || old.count != widget.count) _show();
  }

  /// Brings the chosen one into sight, where not all of them fit.
  void _show() {
    if (!widget.selected) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      // Scrolls no further than needed.
      if (mounted) context.findRenderObject()?.showOnScreen();
    });
  }

  @override
  Widget build(BuildContext context) => Semantics(
    selected: widget.selected,
    button: true,
    child: Material(
      color: widget.selected ? AppColors.beak : context.colors.barRaised,
      shape: const StadiumBorder(),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: widget.onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 44),
          padding: const EdgeInsets.symmetric(horizontal: 11),
          alignment: Alignment.center,
          child: Text(
            [widget.label, ?widget.count].join(' '),
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w600,
              color: widget.selected ? AppColors.onBright : AppColors.onBar,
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
    style: const TextStyle(fontSize: 16, color: AppColors.onBar),
    decoration: const InputDecoration(
      hintText: 'Title, repository, number or author',
      hintStyle: TextStyle(color: AppColors.onBarMuted),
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
    final from = ref.watch(gitProviderProvider);
    final loaded = ref.watch(pullRequestsProvider((from: from, tab: tab)));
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
          ..invalidate(mergeChecksProvider);
        for (final pullRequest in all) {
          final lines = lineCountsProvider((
            from: from,
            of: pullRequest.revision,
          ));
          if (ref.read(lines.exists) && ref.read(lines).hasError) {
            ref.invalidate(lines);
          }
        }
        return Future.wait([
          for (final each in {tab, ...PullRequestTab.values})
            ref.refresh(pullRequestsProvider((from: from, tab: each)).future),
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
    PullRequestTab.drafts: 'There are no drafts.',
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
          style: TextStyle(fontSize: 16, color: context.colors.mutedInk),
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
    final from = ref.watch(gitProviderProvider);
    final commit = (from: from, of: pullRequest.revision);
    final lines = ref.watch(lineCountsProvider(commit)).value;
    final status = pullRequestStatus(
      pullRequest,
      ref.watch(buildsProvider(commit)).current,
      mergeChecks: () => ref
          .watch(mergeChecksProvider((from: from, of: pullRequest.id)))
          .current,
      colors: context.colors,
    );
    final muted = TextStyle(fontSize: 13, color: context.colors.mutedInk);
    return MergeSemantics(
      child: InkWell(
        onTap: () => context.push(pullRequestPath(pullRequest.id)),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 14),
          margin: const EdgeInsets.symmetric(horizontal: 20),
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: context.colors.divider)),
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
