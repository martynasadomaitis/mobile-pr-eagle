import '../core/models.dart';

enum PullRequestTab {
  reviewing('Reviewing'),
  mine('Mine'),
  all('All open');

  const PullRequestTab(this.label);

  final String label;
}

/// Everything the screens need from a Git site. Screens never use a site's own
/// types. Every method throws a [GitException] when it fails.
abstract interface class GitProvider {
  /// Where the pull requests come from, such as `Bitbucket / acme-pay`.
  String get workspaceLabel;

  /// Open pull requests, newest first.
  Future<List<PullRequest>> pullRequests(PullRequestTab tab);

  Future<PullRequest> pullRequest(PullRequestId id);

  Future<LineCounts> lineCounts(PullRequestId id);

  /// Results for the latest commit of the pull request.
  Future<List<BuildResult>> builds(PullRequestId id);

  Future<bool> hasConflicts(PullRequestId id);

  Future<List<ChangedFile>> changedFiles(PullRequestId id);
}

enum GitFailure {
  offline('No connection. Check your internet and try again.'),
  signedOut('You are signed out. Sign in again to continue.'),
  noPermission('You do not have permission to see this.'),
  notFound('This no longer exists, or you cannot see it.'),
  conflict('Someone else changed this. Load it again to see the changes.'),
  rateLimited('Too many requests. Wait a few minutes and try again.');

  const GitFailure(this.message);

  final String message;
}

class GitException implements Exception {
  const GitException(this.failure);

  final GitFailure failure;

  @override
  String toString() => 'GitException: ${failure.name}';
}
