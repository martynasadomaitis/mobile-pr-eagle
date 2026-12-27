import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme.dart';
import '../../app/widgets/avatar.dart';
import '../../app/widgets/ends.dart';
import '../../app/widgets/load_error.dart';
import '../../app/widgets/markdown_text.dart';
import '../../core/age.dart';
import '../../core/models.dart';
import '../../git_providers/providers.dart';
import '../comments/comments.dart';
import '../review_actions/draft_button.dart';
import '../review_actions/review_actions.dart';
import 'pull_request_title.dart';

/// Title, description, reviewers, builds and conflicts.
class OverviewView extends ConsumerWidget {
  const OverviewView(this.pullRequest, {super.key, required this.topInset});

  final PullRequest pullRequest;

  /// Empty space above the content, for a toolbar that covers it.
  final double topInset;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final provider = pullRequestProvider(pullRequest.id);
    final description = pullRequest.description.trim();
    return RefreshIndicator(
      edgeOffset: topInset,
      onRefresh: () => refreshOrTell(context, () async {
        // Also loads the files, builds and conflicts again.
        ref
          ..invalidate(commentsProvider(pullRequest.id))
          ..invalidate(provider);
        final actions = ref.read(
          reviewActionsProvider(pullRequest.id).notifier,
        );
        await ref.read(changedFilesProvider(pullRequest.id).future);
        actions.seeLatest();
        return null;
      }),
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.only(
          top: topInset,
          bottom: MediaQuery.paddingOf(context).bottom,
        ),
        children: [
          // What the page shows can be from before the last action.
          if (ref.watch(provider).hasFailed)
            _Section(
              children: [
                _CheckRow(
                  'Latest version',
                  status: null,
                  failed: true,
                  onRetry: () => ref.invalidate(provider),
                ),
              ],
            ),
          _Section(
            spacing: 10,
            children: [
              PullRequestTitle(pullRequest.title),
              Branches(pullRequest),
              if (pullRequest.state == PullRequestState.open)
                Ends(_Opened(pullRequest), DraftButton(pullRequest))
              else
                _Opened(pullRequest),
              if (description.isEmpty)
                Text(
                  'No description.',
                  style: TextStyle(
                    fontSize: 16,
                    color: context.colors.mutedInk,
                  ),
                )
              else
                MarkdownText(description),
            ],
          ),
          _Reviewers(pullRequest),
          _Checks(pullRequest),
        ],
      ),
    );
  }
}

class _Section extends StatelessWidget {
  const _Section({required this.children, this.spacing = 0});

  final List<Widget> children;
  final double spacing;

  @override
  Widget build(BuildContext context) => Container(
    color: context.colors.surface,
    margin: const EdgeInsets.only(bottom: 10),
    padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: spacing,
      children: children,
    ),
  );
}

class _Opened extends StatelessWidget {
  const _Opened(this.pullRequest);

  final PullRequest pullRequest;

  @override
  Widget build(BuildContext context) {
    final author = pullRequest.author;
    final state = switch (pullRequest.state) {
      PullRequestState.open when pullRequest.isDraft => (
        'Draft',
        context.colors.attention,
      ),
      PullRequestState.open => null,
      PullRequestState.merged => ('Merged', context.colors.added),
      PullRequestState.declined => ('Declined', context.colors.removed),
    };
    return Text.rich(
      TextSpan(
        style: TextStyle(
          fontSize: 14,
          height: 1.4,
          color: context.colors.mutedInk,
        ),
        children: [
          TextSpan(
            text: author.isMe ? 'You' : author.name,
            style: TextStyle(
              fontWeight: FontWeight.w600,
              color: context.colors.ink,
            ),
          ),
          TextSpan(
            text: ' opened this ${formatAgeInSentence(pullRequest.createdOn)}',
          ),
          if (state case (final label, final color)?)
            TextSpan(
              text: ' · $label',
              style: TextStyle(fontWeight: FontWeight.w600, color: color),
            ),
        ],
      ),
    );
  }
}

class _Reviewers extends ConsumerWidget {
  const _Reviewers(this.pullRequest);

  final PullRequest pullRequest;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final approvals = pullRequest.approvals;
    final needed = pullRequest.state == PullRequestState.open
        ? ref
                  .watch(
                    mergeChecksProvider((
                      from: ref.watch(gitProviderProvider),
                      of: pullRequest.id,
                    )),
                  )
                  .current
                  ?.approvalsNeeded ??
              0
        : 0;
    final plural = (needed > 0 ? needed : approvals) == 1 ? '' : 's';
    return _Section(
      spacing: 12,
      children: [
        Ends(
          const Text(
            'Reviewers',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
          ),
          Text(
            needed > 0
                ? '$approvals of $needed approval$plural'
                : '$approvals approval$plural',
            style: TextStyle(fontSize: 14, color: context.colors.mutedInk),
          ),
        ),
        if (pullRequest.reviewers.isEmpty)
          Text(
            'Nobody has reviewed this.',
            style: TextStyle(fontSize: 15, color: context.colors.mutedInk),
          ),
        for (final reviewer in pullRequest.reviewers)
          _reviewer(context, reviewer),
      ],
    );
  }

  Widget _reviewer(BuildContext context, Reviewer reviewer) {
    final person = reviewer.person;
    final (status, color) = switch (reviewer.state) {
      ReviewState.notReviewed => ('Not reviewed', context.colors.attention),
      ReviewState.approved => ('Approved', context.colors.added),
      ReviewState.changesRequested => (
        'Requested changes',
        context.colors.removed,
      ),
    };
    return Row(
      spacing: 12,
      children: [
        Avatar(person, size: 32),
        Expanded(
          child: Ends(
            Text(
              person.isMe ? 'You' : person.name,
              style: const TextStyle(fontSize: 15),
            ),
            _Status(status, color),
          ),
        ),
      ],
    );
  }
}

class _Status extends StatelessWidget {
  const _Status(this.text, this.color);

  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) => Text(
    text,
    style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: color),
  );
}

/// Builds and merge conflicts. They load on their own, so that a slow answer
/// does not hold up the rest.
class _Checks extends ConsumerWidget {
  const _Checks(this.pullRequest);

  final PullRequest pullRequest;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final buildsOfThis = buildsProvider((
      from: ref.watch(gitProviderProvider),
      of: pullRequest.revision,
    ));
    final builds = ref.watch(buildsOfThis);
    return _Section(
      children: [
        if (builds.current case final results? when results.isNotEmpty)
          for (final build in results)
            _CheckRow(build.name, status: _buildStatus(context, build.state))
        else
          _CheckRow(
            'Builds',
            status: builds.hasValue
                ? _Status('None', context.colors.mutedInk)
                : null,
            failed: builds.hasFailed,
            onRetry: () => ref.invalidate(buildsOfThis),
          ),
        // Nobody checks this any more once it is merged or declined.
        if (pullRequest.state == PullRequestState.open) ...[
          const Divider(height: 1),
          _conflicts(context, ref),
        ],
      ],
    );
  }

  Widget _conflicts(BuildContext context, WidgetRef ref) {
    final provider = mergeChecksProvider((
      from: ref.watch(gitProviderProvider),
      of: pullRequest.id,
    ));
    final checks = ref.watch(provider);
    return _CheckRow(
      'Merge conflicts',
      status: switch (checks.value) {
        null => null,
        MergeChecks(hasConflicts: true) => _Status(switch (ref.watch(
          conflictingFilesProvider(pullRequest.id),
        )) {
          AsyncValue(hasFailed: true) => 'Yes, files unknown',
          AsyncValue(value: Set(:final length)) when length > 0 =>
            length == 1 ? 'In 1 file' : 'In $length files',
          _ => 'Yes',
        }, context.colors.removed),
        MergeChecks(hasConflicts: false) => _Status(
          'None',
          context.colors.added,
        ),
        _ => _Status('Unknown', context.colors.mutedInk),
      },
      failed: checks.hasFailed,
      onRetry: () => ref.invalidate(provider),
    );
  }

  Widget _buildStatus(BuildContext context, BuildState state) =>
      switch (state) {
        BuildState.running => _Status('Running', context.colors.attention),
        BuildState.passed => _Status('Passed', context.colors.added),
        BuildState.failed => _Status('Failed', context.colors.removed),
        BuildState.stopped => _Status('Stopped', context.colors.mutedInk),
      };
}

class _CheckRow extends StatelessWidget {
  const _CheckRow(
    this.name, {
    required this.status,
    this.failed = false,
    this.onRetry,
  });

  final String name;

  /// Null while loading.
  final Widget? status;
  final bool failed;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) => Container(
    constraints: const BoxConstraints(minHeight: 44),
    alignment: Alignment.center,
    child: Ends(
      Text(name, style: const TextStyle(fontSize: 15)),
      switch (status) {
        _ when failed => TextButton(
          onPressed: onRetry,
          style: TextButton.styleFrom(foregroundColor: context.colors.link),
          child: const Text('Could not load. Try again'),
        ),
        final status? => status,
        null => Text(
          'Loading',
          style: TextStyle(fontSize: 14, color: context.colors.mutedInk),
        ),
      },
    ),
  );
}
