import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models.dart';
import '../../git_providers/git_provider.dart';
import '../../git_providers/providers.dart';
import '../../git_providers/session.dart';
import 'comment_threads.dart';

/// The comments that the Git site has.
final commentsProvider = AsyncNotifierProvider.autoDispose
    .family<Comments, List<Comment>, PullRequestId>(Comments.new);

class Comments extends AsyncNotifier<List<Comment>> {
  Comments(this.id);

  final PullRequestId id;

  @override
  Future<List<Comment>> build() => ref.watch(gitProviderProvider).comments(id);

  /// Shows a change that the Git site has accepted, without loading everything
  /// again.
  void _change(List<Comment> Function(List<Comment> comments) change) {
    final before = state;
    if (before.value case final comments?) state = AsyncData(change(comments));
    // An answer on its way can be from before the change.
    if (before is! AsyncData || before.isLoading) ref.invalidateSelf();
  }
}

/// What the user is adding, changing or deleting. Also has what could not be
/// sent, so it stays while other screens are open.
final pendingCommentsProvider =
    NotifierProvider.family<
      PendingComments,
      Map<String, PendingComment>,
      PullRequestId
    >(PendingComments.new);

enum PendingKind { add, edit, delete }

class PendingComment {
  const PendingComment(this.kind, this.comment, {this.error});

  final PendingKind kind;

  /// How the comment looks when this is done.
  final Comment comment;

  /// Why it could not be sent, or null while it is on its way.
  final Object? error;
}

/// Keyed by the id of the comment. A new one has a temporary id.
class PendingComments extends Notifier<Map<String, PendingComment>> {
  PendingComments(this.id);

  final PullRequestId id;
  int _lastNew = 0;

  @override
  Map<String, PendingComment> build() {
    ref.watch(userIdProvider);
    return const {};
  }

  /// [replyTo] is the first comment of a thread.
  void add(String text, {CommentPlace? place, Comment? replyTo}) => unawaited(
    _send(
      PendingKind.add,
      Comment(
        id: 'new ${++_lastNew}',
        author: const Person(id: 'me', name: 'You', isMe: true),
        createdOn: DateTime.now(),
        text: text,
        replyTo: replyTo?.id,
        place: replyTo == null ? place : replyTo.place,
      ),
    ),
  );

  /// Changes a comment, or one that could not be sent before.
  void edit(Comment comment, String text) => unawaited(
    _send(
      state[comment.id]?.kind == PendingKind.add
          ? PendingKind.add
          : PendingKind.edit,
      comment.copyWith(text: text),
    ),
  );

  void retry(String commentId) {
    // A second tap can come while it is on its way, or after that.
    if (state[commentId] case PendingComment(
      error: _?,
      :final kind,
      :final comment,
    )) {
      unawaited(_send(kind, comment));
    }
  }

  /// Forgets about a change that was not sent.
  void discard(String commentId) => state = {...state}..remove(commentId);

  /// Hides a comment that [delete] will delete, unless it is [discard]ed.
  void hide(Comment comment) =>
      _put(PendingComment(PendingKind.delete, comment));

  /// Throws when the comment could not be deleted, and then it shows again.
  Future<void> delete(Comment comment) async {
    try {
      await ref.read(gitProviderProvider).deleteComment(id, comment.id);
    } on Object {
      discard(comment.id);
      rethrow;
    }
    _finish(
      comment.id,
      (comments) => [
        for (final each in comments)
          each.id == comment.id ? each.copyWith(isDeleted: true) : each,
      ],
    );
  }

  Future<void> _send(PendingKind kind, Comment comment) async {
    _put(PendingComment(kind, comment));
    final provider = ref.read(gitProviderProvider);
    final user = ref.read(userIdProvider);
    final isNew = kind == PendingKind.add;
    final pullRequest = pullRequestProvider(id);
    final Comment sent;
    try {
      sent = isNew
          ? await provider.addComment(
              id,
              comment.text,
              place: comment.replyTo == null ? comment.place : null,
              // The one that the user sees.
              commit: ref.read(pullRequest.exists)
                  ? ref.read(pullRequest).value?.commit
                  : null,
              replyTo: comment.replyTo,
            )
          : await provider.editComment(id, comment.id, comment.text);
    } on Object catch (error) {
      // The next user must not find it.
      if (ref.read(userIdProvider) != user) return;
      if (error == newCommits) ref.invalidate(pullRequest);
      return _put(PendingComment(kind, comment, error: error));
    }
    _finish(
      comment.id,
      (comments) => isNew
          ? [...comments, sent]
          : [for (final each in comments) each.id == sent.id ? sent : each],
    );
  }

  void _put(PendingComment pending) =>
      state = {...state, pending.comment.id: pending};

  void _finish(
    String commentId,
    List<Comment> Function(List<Comment> comments) change,
  ) {
    final comments = commentsProvider(id);
    // Without a screen that shows them, they load again anyway.
    if (ref.read(comments.exists)) ref.read(comments.notifier)._change(change);
    discard(commentId);
    // The list shows how many there are.
    ref.invalidate(pullRequestsProvider);
  }
}

/// All comments of a pull request with what the user is doing to them, or null
/// until they have loaded.
final threadsProvider = Provider.autoDispose
    .family<List<CommentThread>?, PullRequestId>((ref, id) {
      final comments = ref.watch(commentsProvider(id)).value;
      final pending = ref.watch(pendingCommentsProvider(id));
      return comments == null ? null : buildThreads(comments, pending);
    });

/// What a text is written for. All null means a comment on the pull request.
typedef CommentTarget = ({
  /// The place of a new comment.
  CommentPlace? place,

  /// The first comment of the thread to reply to.
  Comment? replyTo,

  /// The comment to change.
  Comment? editing,
});

const CommentTarget onPullRequest = (place: null, replyTo: null, editing: null);

/// Texts that were not sent yet, to go on with later. Kept while the app runs.
final draftsProvider = Provider((ref) {
  ref.watch(userIdProvider);
  return Drafts();
});

class Drafts {
  final _texts = <Object, String>{};

  /// A comment is another object after loading it again.
  static Object _key(PullRequestId id, CommentTarget target) =>
      (id, target.place, target.replyTo?.id, target.editing?.id);

  String? of(PullRequestId id, CommentTarget target) =>
      _texts[_key(id, target)];

  void keep(PullRequestId id, CommentTarget target, String text) =>
      _texts[_key(id, target)] = text;

  void forget(PullRequestId id, CommentTarget target) =>
      _texts.remove(_key(id, target));
}
