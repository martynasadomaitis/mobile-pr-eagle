import '../core/models.dart';
import 'git_provider.dart';

/// The open pull requests of all followed repositories.
class OpenPullRequests {
  OpenPullRequests(this._repositories, this._loadFrom);

  final List<String> _repositories;
  final Future<List<PullRequest>> Function(String repository) _loadFrom;

  /// Shared by all tabs, which load at the same time.
  Future<List<PullRequest>>? _loading;

  /// Loads them again next time. A list on its way can be from before a change.
  void forget() => _loading = null;

  /// Newest first.
  Future<List<PullRequest>> of(PullRequestTab tab) async {
    final loading = _loading ??= _load();
    final List<PullRequest> open;
    try {
      open = await loading;
    } finally {
      if (identical(loading, _loading)) _loading = null;
    }
    return switch (tab) {
      PullRequestTab.reviewing => [
        for (final each in open)
          if (each.reviewers.any((r) => r.person.isMe && r.isAsked)) each,
      ],
      PullRequestTab.mine => [
        for (final each in open)
          if (each.author.isMe) each,
      ],
      PullRequestTab.drafts => [
        for (final each in open)
          if (each.isDraft) each,
      ],
      PullRequestTab.all => open,
    };
  }

  Future<List<PullRequest>> _load() async {
    final loaded = await Future.wait(_repositories.map(_loadOrName));
    return loaded.expand((each) => each).toList()
      ..sort((a, b) => b.createdOn.compareTo(a.createdOn));
  }

  Future<List<PullRequest>> _loadOrName(String repository) async {
    try {
      return await _loadFrom(repository);
    } on GitException catch (error) {
      if (error.failure != GitFailure.notFound &&
          error.failure != GitFailure.noPermission) {
        rethrow;
      }
      // Leaving it out would hide pull requests without a word.
      throw GitException(
        error.failure,
        error.failure == GitFailure.noPermission
            ? '$repository: ${error.message}'
            : 'You can no longer see $repository. Stop following it on '
                  'the account screen to load the others.',
      );
    }
  }
}
