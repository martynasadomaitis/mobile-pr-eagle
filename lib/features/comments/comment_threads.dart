import '../../core/models.dart';
import 'comments.dart';

/// A comment, and what the user is doing to it.
typedef ThreadComment = ({Comment comment, PendingComment? pending});

/// A comment with the replies to it.
class CommentThread {
  const CommentThread(this.first, this.replies, {this.isResolved = false});

  /// Can be deleted, when it has replies.
  final ThreadComment first;

  /// Oldest first.
  final List<ThreadComment> replies;
  final bool isResolved;

  String get id => first.comment.id;
  CommentPlace? get place => first.comment.place;
  bool get isOutdated => first.comment.isOutdated;
  List<ThreadComment> get all => [first, ...replies];

  /// Whether a reply is on its way, or could not be sent.
  bool get hasPendingReply => replies.any((each) => each.pending != null);

  /// The same for any of the comments.
  bool get hasPending => hasPendingReply || first.pending != null;

  /// When somebody last wrote here.
  DateTime get lastWrittenOn => [
    for (final each in all)
      if (!each.comment.isDeleted) each.comment.createdOn,
  ].fold(first.comment.createdOn, (a, b) => b.isAfter(a) ? b : a);

  /// How many comments show.
  int get count => replies.length + (first.comment.isDeleted ? 0 : 1);
}

int countComments(Iterable<CommentThread> threads) =>
    threads.fold(0, (sum, thread) => sum + thread.count);

/// Groups comments into threads, in the order of their first comments. Answers
/// to replies become replies as well. [resolving] has the ids of the threads
/// that the user is resolving, or opening again.
List<CommentThread> buildThreads(
  List<Comment> comments,
  Map<String, PendingComment> pending, [
  Map<String, bool> resolving = const {},
]) {
  final resolved = {
    for (final comment in comments) comment.id: comment.isResolved,
    ...resolving,
  };
  final shown = <String, ThreadComment>{
    for (final comment in comments)
      comment.id: switch (pending[comment.id]) {
        null => (comment: comment, pending: null),
        PendingComment(kind: PendingKind.delete) => (
          comment: comment.copyWith(isDeleted: true),
          pending: null,
        ),
        final change => (comment: change.comment, pending: change),
      },
    // Also a changed one that is gone, so that the text is not lost.
    for (final each in pending.values)
      if (each.kind != PendingKind.delete)
        each.comment.id: (comment: each.comment, pending: each),
  };
  String rootOf(Comment comment) {
    var root = comment;
    while (true) {
      final parent = shown[root.replyTo]?.comment;
      if (parent == null) return root.id;
      root = parent;
    }
  }

  final replies = <String, List<ThreadComment>>{
    for (final id in shown.keys) id: [],
  };
  final roots = <ThreadComment>[];
  for (final each in shown.values) {
    final root = rootOf(each.comment);
    if (root == each.comment.id) {
      roots.add(each);
    } else if (!each.comment.isDeleted) {
      replies[root]!.add(each);
    }
  }
  return [
    for (final root in roots)
      if (!root.comment.isDeleted || replies[root.comment.id]!.isNotEmpty)
        CommentThread(
          root,
          replies[root.comment.id]!,
          isResolved: resolved[root.comment.id] ?? false,
        ),
  ];
}
