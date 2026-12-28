import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme.dart';
import '../../app/widgets/action_button.dart';
import '../../app/widgets/dark_header.dart';
import '../../app/widgets/load_error.dart';
import '../../app/widgets/text_box.dart';
import '../../app/widgets/toolbar.dart';
import '../../core/models.dart';
import '../../git_providers/git_provider.dart';
import '../../git_providers/providers.dart';
import 'review_actions.dart';

/// Choices for merging a pull request, and the button that does it.
class MergeScreen extends ConsumerStatefulWidget {
  const MergeScreen(this.id, {super.key});

  final PullRequestId id;

  @override
  ConsumerState<MergeScreen> createState() => _MergeScreenState();
}

class _MergeScreenState extends ConsumerState<MergeScreen> {
  final _message = TextEditingController();
  bool _hasOwnMessage = false;

  /// Null until the user chooses something else than the default.
  MergeStrategy? _strategy;
  bool? _deletesBranch;

  bool _isMerging = false;
  Object? _error;

  @override
  void dispose() {
    _message.dispose();
    super.dispose();
  }

  Future<void> _merge(PullRequest pullRequest, MergeStrategy strategy) async {
    if (_isMerging) return;
    setState(() {
      _isMerging = true;
      _error = null;
    });
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    final message = _message.text.trim();
    final MergeResult result;
    try {
      result = await ref.read(reviewActionsProvider(widget.id).notifier).merge((
        strategy: strategy,
        message: strategy.makesCommit && message.isNotEmpty ? message : null,
        deletesSourceBranch: _deletesBranch ?? pullRequest.deletesSourceBranch,
      ));
    } on Object catch (error) {
      if (!mounted) return;
      return setState(() {
        _isMerging = false;
        _error = error;
      });
    }
    if (mounted) navigator.pop();
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(switch (result) {
            MergeResult.merged =>
              'Merged into ${pullRequest.destinationBranch}.',
            MergeResult.queued =>
              '${widget.id.label} is in the merge queue of '
                  '${pullRequest.destinationBranch}.',
          }),
        ),
      );
  }

  static String _messageFor(PullRequest pullRequest) {
    final approvedBy = [
      for (final Reviewer(:person, :state) in pullRequest.reviewers)
        if (state == ReviewState.approved) person.name,
    ];
    return [
      '${pullRequest.title} (#${pullRequest.id.number})',
      if (approvedBy.isNotEmpty) 'Approved by: ${approvedBy.join(', ')}',
    ].join('\n\n');
  }

  @override
  Widget build(BuildContext context) {
    final provider = pullRequestProvider(widget.id);
    final loaded = ref.watch(provider);
    final pullRequest = ref.watch(shownPullRequestProvider(widget.id));
    // Only approvals that the Git site knows belong in the history of a branch.
    if (loaded.value case final confirmed?
        when !_hasOwnMessage && !_isMerging) {
      final message = _messageFor(confirmed);
      if (_message.text != message) _message.text = message;
    }
    final strategy = _strategy ?? pullRequest?.mergeStrategies.first;
    final isOpen = pullRequest?.state == PullRequestState.open;
    final canMerge = pullRequest != null && mayMerge(ref, pullRequest);
    return PopScope(
      canPop: !_isMerging,
      child: ToolbarScreen(
        backgroundColor: context.colors.ground,
        toolbar: Toolbar(
          title: 'Merge #${widget.id.number}',
          subtitle: pullRequest == null
              ? null
              : Text(
                  '${pullRequest.sourceBranch} → '
                  '${pullRequest.destinationBranch}',
                ),
        ),
        bottomBar: pullRequest == null || !(isOpen || _isMerging)
            ? null
            : Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 7,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (_error case final error?)
                      Container(
                        // A long reason scrolls.
                        constraints: BoxConstraints(
                          maxHeight: DarkHeader.isCompact(context) ? 40 : 160,
                        ),
                        margin: const EdgeInsets.only(top: 3, bottom: 10),
                        child: SingleChildScrollView(child: ErrorText(error)),
                      ),
                    ActionButton(
                      'Merge into ${pullRequest.destinationBranch}',
                      isBusy: _isMerging,
                      onPressed: canMerge
                          ? () => _merge(pullRequest, strategy!)
                          : null,
                    ),
                  ],
                ),
              ),
        child: SafeArea(
          top: false,
          child: pullRequest != null
              ? ListView(
                  padding: const EdgeInsets.only(top: Toolbar.rowHeight),
                  children: [
                    _Summary(pullRequest),
                    if (isOpen || _isMerging) ...[
                      _strategies(pullRequest, strategy!),
                      _options(pullRequest, strategy),
                    ],
                  ],
                )
              : loaded.hasFailed
              ? LoadError(
                  error: loaded.error!,
                  onRetry: () => ref.invalidate(provider),
                )
              : const Center(child: CircularProgressIndicator()),
        ),
      ),
    );
  }

  static const _heading = TextStyle(fontSize: 16, fontWeight: FontWeight.w700);

  Widget _strategies(PullRequest pullRequest, MergeStrategy chosen) => _Section(
    children: [
      const Text('Merge strategy', style: _heading),
      const SizedBox(height: 4),
      RadioGroup<MergeStrategy>(
        groupValue: chosen,
        onChanged: (strategy) => setState(() => _strategy = strategy),
        child: Column(
          children: [
            for (final strategy in pullRequest.mergeStrategies)
              RadioListTile(
                value: strategy,
                enabled: !_isMerging,
                dense: true,
                visualDensity: const VisualDensity(vertical: -2),
                contentPadding: EdgeInsets.zero,
                horizontalTitleGap: 6,
                activeColor: context.colors.ink,
                title: Text(
                  strategy.label,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                subtitle: Text(
                  strategy.explain(pullRequest.destinationBranch),
                  style: TextStyle(
                    fontSize: 14,
                    color: context.colors.mutedInk,
                  ),
                ),
              ),
          ],
        ),
      ),
    ],
  );

  Widget _options(PullRequest pullRequest, MergeStrategy strategy) {
    final mustDelete = pullRequest.mustDeleteSourceBranch;
    return _Section(
      children: [
        if (strategy.makesCommit) ...[
          LabeledField(
            'Commit message',
            labelStyle: _heading,
            field: TextField(
              controller: _message,
              onChanged: (_) => _hasOwnMessage = true,
              enabled: !_isMerging,
              minLines: 3,
              maxLines: 8,
              textCapitalization: TextCapitalization.sentences,
              style: const TextStyle(fontSize: 15, height: 1.4),
              decoration: textBox(context),
            ),
          ),
          const SizedBox(height: 4),
        ],
        CheckboxListTile(
          value:
              mustDelete || (_deletesBranch ?? pullRequest.deletesSourceBranch),
          enabled: !_isMerging && !mustDelete,
          onChanged: (value) => setState(() => _deletesBranch = value),
          controlAffinity: ListTileControlAffinity.leading,
          contentPadding: EdgeInsets.zero,
          horizontalTitleGap: 6,
          dense: true,
          activeColor: context.colors.ink,
          checkColor: context.colors.surface,
          title: const Text(
            'Delete the source branch after merging',
            style: TextStyle(fontSize: 15),
          ),
          subtitle: mustDelete
              ? const Text(
                  'The repository is set to do this.',
                  style: TextStyle(fontSize: 14),
                )
              : null,
        ),
      ],
    );
  }
}

extension on MergeStrategy {
  /// Whether there is a new commit that needs a message.
  bool get makesCommit =>
      this != MergeStrategy.fastForward &&
      this != MergeStrategy.rebaseFastForward;

  String get label => switch (this) {
    MergeStrategy.mergeCommit => 'Merge commit',
    MergeStrategy.squash => 'Squash',
    MergeStrategy.fastForward => 'Fast-forward',
    MergeStrategy.squashFastForward => 'Squash, fast-forward only',
    MergeStrategy.rebaseFastForward => 'Rebase, fast-forward',
    MergeStrategy.rebaseMerge => 'Rebase, merge commit',
  };

  String explain(String branch) => switch (this) {
    MergeStrategy.mergeCommit => 'Keep every commit and add a merge commit',
    MergeStrategy.squash => 'Combine all commits into one',
    MergeStrategy.fastForward => 'Move $branch forward, with no merge commit',
    MergeStrategy.squashFastForward =>
      'Combine all commits into one, if $branch has no newer ones',
    MergeStrategy.rebaseFastForward =>
      'Put every commit on top of $branch, with no merge commit',
    MergeStrategy.rebaseMerge =>
      'Put every commit on top of $branch and add a merge commit',
  };
}

class _Section extends StatelessWidget {
  const _Section({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.only(bottom: 8),
    child: Material(
      color: context.colors.surface,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: children,
        ),
      ),
    ),
  );
}

/// Approvals, builds and conflicts, and whether it is a draft.
class _Summary extends ConsumerWidget {
  const _Summary(this.pullRequest);

  final PullRequest pullRequest;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final PullRequest(:approvals, :state) = pullRequest;
    final from = ref.watch(gitProviderProvider);
    // Nobody checks this any more once it is merged or declined.
    final loading = state == PullRequestState.open
        ? ref.watch(mergeChecksProvider((from: from, of: pullRequest.id)))
        : null;
    final checks = loading?.current;
    final needed = checks?.approvalsNeeded ?? 0;
    final builds = ref.watch(
      buildsProvider((from: from, of: pullRequest.revision)),
    );
    bool anyBuild(BuildState state) =>
        builds.current?.any((build) => build.state == state) ?? false;
    final AppColors(
      added: good,
      removed: bad,
      attention: unsure,
      mutedInk: plain,
    ) = context.colors;
    final facts = [
      switch (state) {
        PullRequestState.open when pullRequest.isDraft => ('Draft', unsure),
        PullRequestState.open => null,
        PullRequestState.merged => ('Already merged', good),
        PullRequestState.declined => ('Declined', bad),
      },
      approvals < needed
          ? ('$approvals of $needed approvals', unsure)
          : (
              approvals == 1 ? '1 approval' : '$approvals approvals',
              approvals > 0 ? good : plain,
            ),
      switch (builds.current) {
        null => (builds.hasFailed ? 'Builds unknown' : 'Builds…', plain),
        [] => ('No builds', plain),
        _ when anyBuild(BuildState.failed) => ('Build failed', bad),
        _ when anyBuild(BuildState.running) => ('Build running', unsure),
        _ when anyBuild(BuildState.stopped) => ('Build stopped', unsure),
        _ => ('Build passed', good),
      },
      if (loading != null)
        switch (checks?.hasConflicts) {
          null when checks == null && !loading.hasFailed => (
            'Conflicts…',
            plain,
          ),
          null => ('Conflicts unknown', plain),
          true => ('Merge conflicts', bad),
          false => ('No conflicts', good),
        },
      if (!pullRequest.isDraft && (checks?.isBlocked ?? false))
        ('Blocked by a merge rule', bad),
    ];
    return _Section(
      children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          spacing: 16,
          runSpacing: 4,
          children: [
            for (final (text, color) in facts.nonNulls)
              Text(
                text,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: color,
                ),
              ),
          ],
        ),
        const SizedBox(height: 4),
      ],
    );
  }
}
