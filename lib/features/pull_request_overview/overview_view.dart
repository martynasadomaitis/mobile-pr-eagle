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
      onRefresh: () => refreshOrTell(context, () {
        // Also loads the files, builds and conflicts again.
        ref
          ..invalidate(commentsProvider(pullRequest.id))
          ..invalidate(provider);
        return ref.read(changedFilesProvider(pullRequest.id).future);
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
              _Opened(pullRequest),
              if (description.isEmpty)
                const Text(
                  'No description.',
                  style: TextStyle(fontSize: 16, color: AppColors.mutedInk),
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
    color: AppColors.surface,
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
      PullRequestState.open => null,
      PullRequestState.merged => ('Merged', AppColors.added),
      PullRequestState.declined => ('Declined', AppColors.removed),
    };
    return Text.rich(
      TextSpan(
        style: const TextStyle(
          fontSize: 14,
          height: 1.4,
          color: AppColors.mutedInk,
        ),
        children: [
          TextSpan(
            text: author.isMe ? 'You' : author.name,
            style: const TextStyle(
              fontWeight: FontWeight.w600,
              color: AppColors.ink,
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

class _Reviewers extends StatelessWidget {
  const _Reviewers(this.pullRequest);

  final PullRequest pullRequest;

  @override
  Widget build(BuildContext context) {
    final approvals = pullRequest.approvals;
    final needed = pullRequest.approvalsNeeded ?? 0;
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
            style: const TextStyle(fontSize: 14, color: AppColors.mutedInk),
          ),
        ),
        if (pullRequest.reviewers.isEmpty)
          const Text(
            'Nobody has reviewed this.',
            style: TextStyle(fontSize: 15, color: AppColors.mutedInk),
          ),
        for (final reviewer in pullRequest.reviewers) _reviewer(reviewer),
      ],
    );
  }

  Widget _reviewer(Reviewer reviewer) {
    final person = reviewer.person;
    final (status, color) = switch (reviewer.state) {
      ReviewState.notReviewed => ('Not reviewed', AppColors.attention),
      ReviewState.approved => ('Approved', AppColors.added),
      ReviewState.changesRequested => ('Requested changes', AppColors.removed),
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
    final buildsOfThis = buildsProvider(pullRequest.revision);
    final conflictsOfThis = hasConflictsProvider(pullRequest.id);
    final builds = ref.watch(buildsOfThis);
    final conflicts = ref.watch(conflictsOfThis);
    return _Section(
      children: [
        if (builds.current case final results? when results.isNotEmpty)
          for (final build in results)
            _CheckRow(build.name, status: _buildStatus(build.state))
        else
          _CheckRow(
            'Builds',
            status: builds.hasValue
                ? const _Status('None', AppColors.mutedInk)
                : null,
            failed: builds.hasFailed,
            onRetry: () => ref.invalidate(buildsOfThis),
          ),
        const Divider(height: 1),
        _CheckRow(
          'Merge conflicts',
          status: switch (conflicts.value) {
            null => null,
            true => const _Status('Yes', AppColors.removed),
            false => const _Status('None', AppColors.added),
          },
          failed: conflicts.hasFailed,
          onRetry: () => ref.invalidate(conflictsOfThis),
        ),
      ],
    );
  }

  Widget _buildStatus(BuildState state) => switch (state) {
    BuildState.running => const _Status('Running', AppColors.attention),
    BuildState.passed => const _Status('Passed', AppColors.added),
    BuildState.failed => const _Status('Failed', AppColors.removed),
    BuildState.stopped => const _Status('Stopped', AppColors.mutedInk),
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
          style: TextButton.styleFrom(foregroundColor: AppColors.link),
          child: const Text('Could not load. Try again'),
        ),
        final status? => status,
        null => const Text(
          'Loading',
          style: TextStyle(fontSize: 14, color: AppColors.mutedInk),
        ),
      },
    ),
  );
}
