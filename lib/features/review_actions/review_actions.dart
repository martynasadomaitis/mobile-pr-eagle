import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models.dart';
import '../../git_providers/git_provider.dart';
import '../../git_providers/providers.dart';
import '../../git_providers/session.dart';
import '../comments/comments.dart';

/// Approves, declines and merges a pull request, or changes whether it is a
/// draft. Its value is the approval that the user gave or took back, until the
/// pull request has loaded with it.
final reviewActionsProvider = NotifierProvider.autoDispose
    .family<ReviewActions, bool?, PullRequestId>(ReviewActions.new);

/// The pull request with the user's own approval already in it.
final shownPullRequestProvider = Provider.autoDispose
    .family<PullRequest?, PullRequestId>((ref, id) {
      final loaded = ref.watch(pullRequestProvider(id)).value;
      final isApproved = ref.watch(reviewActionsProvider(id));
      return loaded == null || isApproved == null
          ? loaded
          : loaded.withMyApproval(isApproved: isApproved);
    });

/// Why the user declines a pull request.
final declineReasonProvider = Provider.family<DeclineReason, PullRequestId>(
  (ref, id) =>
      ref.watch(unsentProvider).keep((DeclineReason, id), DeclineReason.new),
);

class DeclineReason {
  String text = '';

  /// The reason that was posted, although declining failed after it.
  String? _posted;
}

/// Whether nothing is known that surely stops a merge. The Git site decides
/// about the rest.
bool mayMerge(WidgetRef ref, PullRequest pullRequest) =>
    pullRequest.state == PullRequestState.open &&
    !pullRequest.isDraft &&
    !(ref
            .watch(
              mergeChecksProvider((
                from: ref.watch(gitProviderProvider),
                of: pullRequest.id,
              )),
            )
            .current
            ?.hasConflicts ??
        false);

const _newCommits = GitException(
  GitFailure.conflict,
  'There are new commits. Look at the changes, and then try again.',
);

/// Every action throws when it fails. Nothing is tried again by itself. The one
/// who started an action also finishes it, after switching accounts too.
class ReviewActions extends Notifier<bool?> {
  ReviewActions(this.id);

  final PullRequestId id;

  /// The commit that the user has seen, and the newer one that they were told
  /// about. The app also loads the pull request again by itself, and what comes
  /// with that does not count as seen.
  String? _seen;
  String? _told;

  /// Completes without an error when the approval was sent, or failed.
  Future<void>? _sendingApproval;

  @override
  bool? build() {
    // What another user did does not count.
    ref.watch(userIdProvider);
    _sendingApproval = null;
    _told = null;
    _seen = _shownCommit;
    ref.listen(pullRequestProvider(id), (_, loaded) {
      _seen ??= loaded.value?.commit;
      if (loaded is AsyncData &&
          !loaded.isLoading &&
          _sendingApproval == null) {
        state = null;
      }
    });
    return null;
  }

  /// The user has asked for the latest version, and it has loaded.
  void seeLatest() => _seen = _shownCommit;

  String? get _shownCommit => ref.read(pullRequestProvider(id)).value?.commit;

  Future<void> setApproved(bool isApproved) async {
    if (_sendingApproval != null) return;
    final done = Completer<void>();
    _sendingApproval = done.future;
    final release = _keepAlive();
    final before = state;
    final shown = _shownCommit;
    final provider = ref.read(gitProviderProvider);
    bool isSameUser() => identical(_sendingApproval, done.future);
    state = isApproved;
    try {
      if (isApproved) await _expectNothingNew(provider, shown);
      await provider.setApproved(id, isApproved: isApproved);
    } on Object {
      if ((await _load(provider))?.isApprovedByMe != isApproved) {
        if (ref.mounted && isSameUser()) state = before;
        rethrow;
      }
    } finally {
      if (isSameUser()) _sendingApproval = null;
      done.complete();
      _loadAgain();
      release();
    }
  }

  /// Posts the [DeclineReason] as a comment first, unless it is empty.
  Future<void> decline() async {
    final kept = ref.read(declineReasonProvider(id));
    await _send(_isIn(PullRequestState.declined), (provider) async {
      final reason = kept.text.trim();
      if (reason.isNotEmpty && reason != kept._posted) {
        try {
          await provider.addComment(id, reason);
        } on Object {
          if (!await _hasPosted(provider, reason)) rethrow;
        }
        kept._posted = reason;
        if (ref.mounted) ref.invalidate(commentsProvider(id));
      }
      await provider.decline(id);
    });
  }

  Future<MergeResult> merge(MergeChoices choices) async {
    final shown = _shownCommit;
    final result = await _send(_isIn(PullRequestState.merged), (
      provider,
    ) async {
      await _expectNothingNew(provider, shown);
      return await provider.merge(id, choices);
    });
    return result ?? MergeResult.merged;
  }

  /// Completes when the pull request has loaded with the change.
  Future<void> setDraft(bool isDraft) async {
    bool isDone(PullRequest now) => now.isDraft == isDraft;
    try {
      await _send(
        isDone,
        (provider) => provider.setDraft(id, isDraft: isDraft),
      );
    } on Object {
      // This can load although the check after the error did not.
      final now = await _loaded();
      if (now == null || !isDone(now)) rethrow;
    }
    await _loaded();
  }

  /// What the screen shows next, or null when it says that this failed.
  Future<PullRequest?> _loaded() async {
    try {
      return await ref.read(pullRequestProvider(id).future);
    } on Object {
      return null;
    }
  }

  /// Throws when the author has pushed commits that the user does not know
  /// about. The Git site would approve or merge those too. Once told, the user
  /// can go on when they are [shown].
  Future<void> _expectNothingNew(GitProvider provider, String? shown) async {
    final latest = (await provider.pullRequest(id)).commit;
    if (latest == _told && latest == shown) _seen = latest;
    if (latest == _seen) return;
    _told = latest;
    throw _newCommits;
  }

  static bool Function(PullRequest) _isIn(PullRequestState state) =>
      (now) => now.state == state;

  /// Gives null when the answer got lost, but the pull request [isDone].
  Future<T?> _send<T>(
    bool Function(PullRequest now) isDone,
    Future<T> Function(GitProvider provider) send,
  ) async {
    final provider = ref.read(gitProviderProvider);
    final release = _keepAlive();
    try {
      // It may be the last approval that merging needs.
      await _sendingApproval;
      return await send(provider);
    } on Object {
      final now = await _load(provider);
      if (now == null || !isDone(now)) rethrow;
      return null;
    } finally {
      _loadAgain();
      release();
    }
  }

  /// Lets an action go on when the screen is closed, until the result is
  /// called. After switching accounts, this keeps nothing: the pull request
  /// would show as the one before saw it.
  void Function() _keepAlive() {
    final link = ref.keepAlive();
    final user = ref.container.listen(userIdProvider, (_, _) => link.close());
    return () {
      user.close();
      link.close();
    };
  }

  /// How it is now, or null when that is unknown too.
  Future<PullRequest?> _load(GitProvider provider) async {
    try {
      return await provider.pullRequest(id);
    } on Object {
      return null;
    }
  }

  /// Whether the comment is there although its answer got lost.
  Future<bool> _hasPosted(GitProvider provider, String text) async {
    try {
      return (await provider.comments(id)).any(
        (each) => each.author.isMe && each.place == null && each.text == text,
      );
    } on Object {
      return false;
    }
  }

  void _loadAgain() {
    // After switching accounts, everything loads again anyway.
    if (!ref.mounted) return;
    ref
      ..invalidate(pullRequestProvider(id))
      ..invalidate(pullRequestsProvider);
  }
}
