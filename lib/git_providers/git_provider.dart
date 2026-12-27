import 'dart:typed_data';

import '../core/models.dart';

enum PullRequestTab {
  reviewing('Reviewing'),
  mine('Mine'),
  drafts('Drafts'),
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

  /// For an open pull request.
  Future<MergeChecks> mergeChecks(PullRequestId id);

  /// The paths of the files that conflict with the destination branch, for an
  /// open pull request. The other branch can have given one another name.
  Future<Set<String>> conflictingFiles(PullRequestId id);

  /// What the destination branch changed in a file since the branches parted,
  /// like [fileDiff]. Empty when it did not change the file.
  Future<String> destinationDiff(Revision revision, ChangedFile file);

  /// The files that the pull request changed up to this commit.
  Future<List<ChangedFile>> changedFiles(Revision revision);

  /// What the pull request changed in a file up to this commit, in Git's
  /// unified diff format.
  Future<String> fileDiff(Revision revision, ChangedFile file);

  /// The whole file at this commit. Fails for a deleted file.
  Future<String> fileContent(Revision revision, ChangedFile file);

  /// The whole file before or after the change, also when it is not text. Fails
  /// for a version that does not exist.
  Future<Uint8List> fileBytes(
    Revision revision,
    ChangedFile file,
    FileSide side,
  );

  /// Any file of the repository before or after the change, also one that the
  /// pull request did not change.
  Future<Uint8List> repositoryFile(
    Revision revision,
    String path,
    FileSide side,
  );

  /// How many bytes [fileBytes] has, without loading them.
  Future<int> fileSize(Revision revision, ChangedFile file, FileSide side);

  /// All comments with their replies, oldest first.
  Future<List<Comment>> comments(PullRequestId id);

  /// Comments on [place], or on the pull request as a whole. A reply is about
  /// the same place as the comment it answers. Fails with [newCommits] when
  /// [place] is from another [commit] than the latest one.
  Future<Comment> addComment(
    PullRequestId id,
    String text, {
    CommentPlace? place,
    String? commit,
    String? replyTo,
  });

  Future<Comment> editComment(PullRequestId id, String commentId, String text);

  Future<void> deleteComment(PullRequestId id, String commentId);

  /// Marks the thread that starts with this comment as done, or opens it again.
  /// Anyone who can see the pull request may do that.
  Future<void> setResolved(
    PullRequestId id,
    String commentId, {
    required bool isResolved,
  });

  /// Gives or takes back the approval of the signed-in user.
  Future<void> setApproved(PullRequestId id, {required bool isApproved});

  Future<void> decline(PullRequestId id);

  Future<MergeResult> merge(PullRequestId id, MergeChoices choices);

  /// Leaves everything else as it is, also whether it is a draft.
  Future<void> editPullRequest(
    PullRequestId id, {
    required String title,
    required String description,
  });

  /// Turns an open pull request into a draft, or asks for its review.
  Future<void> setDraft(PullRequestId id, {required bool isDraft});
}

/// A comment could end up at other lines than those that the user saw.
const newCommits = GitException(
  GitFailure.conflict,
  'There are new commits. Check that the comment is still at the right line, '
  'and then try again.',
);

/// Some Git sites first put a pull request in a queue, where it can wait for a
/// long time.
enum MergeResult { merged, queued }

/// What the user chose for a merge. Without a [message], the Git site writes
/// one if it needs it.
typedef MergeChoices = ({
  MergeStrategy strategy,
  String? message,
  bool deletesSourceBranch,
});

enum GitFailure {
  offline('No connection. Check your internet and try again.'),
  signedOut('You are signed out. Sign in again to continue.'),
  noPermission('You do not have permission for this.'),
  notFound('This no longer exists, or you cannot see it.'),
  conflict('Someone else changed this. Load it again to see the changes.'),
  refused('The Git site did not allow this.'),
  tooLarge('This is too large to show on a phone.'),
  rateLimited('Too many requests. Wait a few minutes and try again.');

  const GitFailure(this.message);

  final String message;
}

class GitException implements Exception {
  const GitException(this.failure, [this.reason]);

  final GitFailure failure;

  /// Why, in the words of the Git site.
  final String? reason;

  /// What to tell the user.
  String get message => reason ?? failure.message;

  @override
  String toString() => 'GitException: ${failure.name}';
}
