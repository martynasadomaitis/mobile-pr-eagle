import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models.dart';
import '../../git_providers/git_provider.dart';
import '../../git_providers/providers.dart';
import '../../git_providers/session.dart';
import '../comments/comments.dart';

/// Approves, declines and merges a pull request. Its value is the approval that
/// the user gave or took back, until the pull request has loaded with it.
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

/// Why the user declines a pull request, kept while the app runs.
final declineReasonProvider = Provider.family<DeclineReason, PullRequestId>((
  ref,
  _,
) {
  ref.watch(userIdProvider);
  return DeclineReason();
});

class DeclineReason {
  String text = '';

  /// The reason that was posted, although declining failed after it.
  String? _posted;
}

const _newCommits = GitException(
  GitFailure.conflict,
  'There are new commits. Look at the changes, and then try again.',
);

/// Every action throws when it fails. Nothing is tried again by itself.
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

  GitProvider get _provider => ref.read(gitProviderProvider);

  @override
  bool? build() {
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
    // Goes on when the screen is closed.
    final link = ref.keepAlive();
    final before = state;
    final shown = _shownCommit;
    state = isApproved;
    try {
      if (isApproved) await _expectNothingNew(shown);
      await _provider.setApproved(id, isApproved: isApproved);
    } on Object {
      if ((await _load())?.isApprovedByMe != isApproved) {
        state = before;
        rethrow;
      }
    } finally {
      _sendingApproval = null;
      done.complete();
      _loadAgain();
      link.close();
    }
  }

  /// Posts the [DeclineReason] as a comment first, unless it is empty.
  Future<void> decline() => _endWith(PullRequestState.declined, () async {
    final kept = ref.read(declineReasonProvider(id));
    final reason = kept.text.trim();
    if (reason.isNotEmpty && reason != kept._posted) {
      try {
        await _provider.addComment(id, reason);
      } on Object {
        if (!await _hasPosted(reason)) rethrow;
      }
      kept._posted = reason;
      ref.invalidate(commentsProvider(id));
    }
    await _provider.decline(id);
  });

  Future<MergeResult> merge(MergeChoices choices) async {
    final shown = _shownCommit;
    final result = await _endWith(PullRequestState.merged, () async {
      await _expectNothingNew(shown);
      return await _provider.merge(id, choices);
    });
    return result ?? MergeResult.merged;
  }

  /// Throws when the author has pushed commits that the user does not know
  /// about. The Git site would approve or merge those too. Once told, the user
  /// can go on when they are [shown].
  Future<void> _expectNothingNew(String? shown) async {
    final latest = (await _provider.pullRequest(id)).commit;
    if (latest == _told && latest == shown) _seen = latest;
    if (latest == _seen) return;
    _told = latest;
    throw _newCommits;
  }

  /// Gives null when the answer got lost, but the pull request is in [state].
  Future<T?> _endWith<T>(
    PullRequestState state,
    Future<T> Function() send,
  ) async {
    final link = ref.keepAlive();
    try {
      // It may be the last approval that merging needs.
      await _sendingApproval;
      return await send();
    } on Object {
      if ((await _load())?.state != state) rethrow;
      return null;
    } finally {
      _loadAgain();
      link.close();
    }
  }

  /// How it is now, or null when that is unknown too.
  Future<PullRequest?> _load() async {
    try {
      return await _provider.pullRequest(id);
    } on Object {
      return null;
    }
  }

  /// Whether the comment is there although its answer got lost.
  Future<bool> _hasPosted(String text) async {
    try {
      return (await _provider.comments(id)).any(
        (each) => each.author.isMe && each.place == null && each.text == text,
      );
    } on Object {
      return false;
    }
  }

  void _loadAgain() => ref
    ..invalidate(pullRequestProvider(id))
    ..invalidate(pullRequestsProvider);
}
