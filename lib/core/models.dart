import 'package:flutter/foundation.dart';

/// Identifies a pull request. [repository] includes the workspace, such as
/// `acme-pay/billing-api`.
typedef PullRequestId = ({String repository, int number});

extension PullRequestIdText on PullRequestId {
  /// Without the workspace, such as `billing-api #482`.
  String get label => '${repository.split('/').last} #$number';
}

@immutable
class Person {
  const Person({required this.id, required this.name, this.isMe = false});

  final String id;
  final String name;

  /// Whether this is the signed-in user.
  final bool isMe;
}

enum ReviewState { notReviewed, approved, changesRequested }

@immutable
class Reviewer {
  const Reviewer(this.person, [this.state = ReviewState.notReviewed]);

  final Person person;
  final ReviewState state;
}

/// A pull request at one commit. Data that belongs to a commit stays valid
/// until there is a new one.
typedef Revision = ({PullRequestId id, String commit});

enum PullRequestState { open, merged, declined }

@immutable
class PullRequest {
  const PullRequest({
    required this.id,
    required this.title,
    required this.author,
    required this.createdOn,
    required this.sourceBranch,
    required this.destinationBranch,
    required this.commit,
    this.description = '',
    this.state = PullRequestState.open,
    this.reviewers = const [],
    this.approvalsNeeded,
    this.commentCount = 0,
  });

  final PullRequestId id;
  final String title;

  /// Markdown source.
  final String description;
  final Person author;
  final DateTime createdOn;
  final PullRequestState state;
  final String sourceBranch;
  final String destinationBranch;

  /// The latest commit of the source branch.
  final String commit;
  final List<Reviewer> reviewers;

  /// How many approvals merging needs, or null when that is not known.
  final int? approvalsNeeded;
  final int commentCount;

  Revision get revision => (id: id, commit: commit);

  int get approvals =>
      reviewers.where((r) => r.state == ReviewState.approved).length;
}

typedef LineCounts = ({int added, int removed});

LineCounts totalLines(List<ChangedFile> files) => files.fold(
  (added: 0, removed: 0),
  (sum, file) => (
    added: sum.added + file.lines.added,
    removed: sum.removed + file.lines.removed,
  ),
);

enum BuildState { running, passed, failed, stopped }

@immutable
class BuildResult {
  const BuildResult(this.name, this.state);

  final String name;
  final BuildState state;
}

enum FileChange { added, modified, deleted, renamed }

@immutable
class ChangedFile {
  const ChangedFile({
    required this.path,
    required this.change,
    required this.fingerprint,
    this.oldPath,
    this.lines = (added: 0, removed: 0),
    this.isBinary = false,
    this.commentCount = 0,
  });

  final String path;

  /// Set for renamed files.
  final String? oldPath;
  final FileChange change;

  /// Changes whenever the file's diff changes.
  final String fingerprint;
  final LineCounts lines;
  final bool isBinary;
  final int commentCount;

  String get name => path.split('/').last;

  /// Whether there is an old version to compare with a new one.
  bool get hasBothVersions =>
      change != FileChange.added && change != FileChange.deleted;

  /// Files with the same diff are equal, also after loading them again.
  @override
  bool operator ==(Object other) =>
      other is ChangedFile &&
      other.path == path &&
      other.oldPath == oldPath &&
      other.change == change &&
      other.fingerprint == fingerprint;

  @override
  int get hashCode => Object.hash(path, oldPath, change, fingerprint);
}
