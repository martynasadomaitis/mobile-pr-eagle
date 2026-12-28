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
  const Reviewer(
    this.person, [
    this.state = ReviewState.notReviewed,
    this.isAsked = true,
  ]);

  final Person person;
  final ReviewState state;

  /// False for someone who reviews without having been asked to.
  final bool isAsked;
}

/// A pull request at one commit. Data that belongs to a commit stays valid
/// until there is a new one.
typedef Revision = ({PullRequestId id, String commit});

enum PullRequestState { open, merged, declined }

/// How the commits of a pull request end up in the destination branch.
enum MergeStrategy {
  mergeCommit,
  squash,
  fastForward,
  squashFastForward,
  rebaseFastForward,
  rebaseMerge,
}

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
    this.isDraft = false,
    this.reviewers = const [],
    this.commentCount = 0,
    this.mergeStrategies = const [MergeStrategy.mergeCommit],
    this.deletesSourceBranch = false,
    this.mustDeleteSourceBranch = false,
    this.canBeApproved = true,
  });

  final PullRequestId id;
  final String title;

  /// Markdown source.
  final String description;
  final Person author;
  final DateTime createdOn;
  final PullRequestState state;

  /// Whether the author has not asked for a review yet. It cannot be merged.
  final bool isDraft;
  final String sourceBranch;
  final String destinationBranch;

  /// The latest commit of the source branch.
  final String commit;
  final List<Reviewer> reviewers;

  final int commentCount;

  /// The ones that the destination branch allows, with its default first.
  final List<MergeStrategy> mergeStrategies;

  /// Whether the author wants the source branch deleted after merging.
  final bool deletesSourceBranch;

  /// Whether the Git site deletes the source branch whatever the user chooses.
  final bool mustDeleteSourceBranch;

  /// Whether the user may approve it. Some Git sites do not let authors approve
  /// their own pull requests.
  final bool canBeApproved;

  Revision get revision => (id: id, commit: commit);

  int get approvals =>
      reviewers.where((r) => r.state == ReviewState.approved).length;

  bool get isApprovedByMe =>
      reviewers.any((r) => r.person.isMe && r.state == ReviewState.approved);

  /// This with the approval of the signed-in user given or taken back.
  /// [me] is needed only by someone who does not review it yet.
  PullRequest withMyApproval({required bool isApproved, Person? me}) {
    final mine = reviewers.where((r) => r.person.isMe).firstOrNull;
    final isAsked = mine?.isAsked ?? false;
    final now = isAsked || isApproved
        ? Reviewer(
            mine?.person ??
                me ??
                const Person(id: 'me', name: 'You', isMe: true),
            isApproved ? ReviewState.approved : ReviewState.notReviewed,
            isAsked,
          )
        : null;
    return copyWith(
      reviewers: [
        for (final reviewer in reviewers)
          if (reviewer != mine) reviewer else ?now,
        if (mine == null) ?now,
      ],
    );
  }

  PullRequest copyWith({
    String? commit,
    String? title,
    String? description,
    PullRequestState? state,
    bool? isDraft,
    List<Reviewer>? reviewers,
    int? commentCount,
  }) => PullRequest(
    id: id,
    title: title ?? this.title,
    description: description ?? this.description,
    author: author,
    createdOn: createdOn,
    state: state ?? this.state,
    isDraft: isDraft ?? this.isDraft,
    sourceBranch: sourceBranch,
    destinationBranch: destinationBranch,
    commit: commit ?? this.commit,
    reviewers: reviewers ?? this.reviewers,
    commentCount: commentCount ?? this.commentCount,
    mergeStrategies: mergeStrategies,
    deletesSourceBranch: deletesSourceBranch,
    mustDeleteSourceBranch: mustDeleteSourceBranch,
    canBeApproved: canBeApproved,
  );
}

typedef LineCounts = ({int added, int removed});

LineCounts totalLines(List<ChangedFile> files) => files.fold(
  (added: 0, removed: 0),
  (sum, file) => (
    added: sum.added + file.lines.added,
    removed: sum.removed + file.lines.removed,
  ),
);

/// What merging needs. Null stands for what the Git site does not know.
typedef MergeChecks = ({
  int? approvalsNeeded,
  bool? hasConflicts,

  /// Whether another rule is not met, such as one about open tasks.
  bool isBlocked,
});

enum BuildState { running, passed, failed, stopped }

@immutable
class BuildResult {
  const BuildResult(this.name, this.state);

  final String name;
  final BuildState state;
}

enum FileChange { added, modified, deleted, renamed }

String _extensionOf(String path) =>
    path.split('/').last.split('.').last.toLowerCase();

/// Whether a file is a drawing that is written as text, by its name.
bool isSvgPath(String path) => _extensionOf(path) == 'svg';

@immutable
class ChangedFile {
  const ChangedFile({
    required this.path,
    required this.change,
    required this.fingerprint,
    this.oldPath,
    this.lines = (added: 0, removed: 0),
    this.isBinary = false,
  });

  final String path;

  /// Set for renamed files.
  final String? oldPath;
  final FileChange change;

  /// Changes whenever the file's diff changes.
  final String fingerprint;
  final LineCounts lines;
  final bool isBinary;

  String get name => path.split('/').last;

  String get _extension => _extensionOf(path);

  /// Whether it is an image made of pixels, by its name.
  bool get isPhoto => const {
    'png',
    'jpg',
    'jpeg',
    'gif',
    'webp',
    'bmp',
    'ico',
    'avif',
    'heic',
    'heif',
  }.contains(_extension);

  /// Whether it is a drawing that is written as text.
  bool get isSvg => isSvgPath(path);

  bool get isMarkdown =>
      const {'md', 'markdown', 'mdown', 'mkd'}.contains(_extension);

  /// Whether one of [paths] is this file, by its name before or after the
  /// change.
  bool isIn(Set<String> paths) =>
      paths.contains(path) || paths.contains(oldPath);

  bool hasVersion(FileSide side) =>
      change != (side == FileSide.old ? FileChange.added : FileChange.deleted);

  /// Whether there is an old version to compare with a new one.
  bool get hasBothVersions => FileSide.values.every(hasVersion);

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

/// The file before and after the change.
enum FileSide { old, now }

/// Lines of a file, by their number on one side of the change.
typedef FileLines = ({FileSide side, int first, int last});

/// What a comment is about: a whole file, or some of its lines.
typedef CommentPlace = ({String path, FileLines? lines});

@immutable
class Comment {
  const Comment({
    required this.id,
    required this.author,
    required this.createdOn,
    required this.text,
    this.replyTo,
    this.place,
    this.isOutdated = false,
    this.isDeleted = false,
    this.isResolved = false,
    this.canBeAnswered = true,
    this.canBeDeleted = true,
  });

  final String id;
  final Person author;
  final DateTime createdOn;

  /// Markdown source.
  final String text;

  /// The id of the comment that this one answers.
  final String? replyTo;

  /// Null for a comment on the pull request as a whole. Replies have the place
  /// of the comment they answer.
  final CommentPlace? place;

  /// Whether the lines have changed since, so that they cannot be shown.
  final bool isOutdated;

  /// Deleted comments are still there while they have replies.
  final bool isDeleted;

  /// Whether the thread that starts with this comment is done.
  final bool isResolved;

  /// Whether it can have replies and be resolved. Some Git sites allow that only
  /// for comments in files.
  final bool canBeAnswered;

  /// Whether its author can delete it.
  final bool canBeDeleted;

  Comment copyWith({
    String? text,
    CommentPlace? place,
    bool? isOutdated,
    bool? isDeleted,
    bool? isResolved,
  }) => Comment(
    id: id,
    author: author,
    createdOn: createdOn,
    text: text ?? this.text,
    replyTo: replyTo,
    place: place ?? this.place,
    isOutdated: isOutdated ?? this.isOutdated,
    isDeleted: isDeleted ?? this.isDeleted,
    isResolved: isResolved ?? this.isResolved,
    canBeAnswered: canBeAnswered,
    canBeDeleted: canBeDeleted,
  );
}
