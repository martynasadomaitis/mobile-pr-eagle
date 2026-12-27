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

/// The texts that were sent for a new comment before, and the ids of all
/// comments from before the first time. These are null if they had not loaded.
typedef Tries = ({Set<String> texts, Set<String>? older});

class PendingComment {
  const PendingComment(this.kind, this.comment, {this.error, this.tries});

  final PendingKind kind;

  /// How the comment looks when this is done.
  final Comment comment;

  /// Why it could not be sent, or null while it is on its way.
  final Object? error;

  /// Set for a new comment that was sent before. It can be there although only
  /// its answer got lost.
  final Tries? tries;
}

/// The changes of one user, by the id of the comment.
class _Pending {
  Map<String, PendingComment> all = const {};
}

final _pendingProvider = Provider.family<_Pending, PullRequestId>(
  (ref, id) => ref.watch(unsentProvider).keep((_Pending, id), _Pending.new),
);

/// Who sends something. It stays the same person after switching accounts.
typedef _Sender = ({_Pending pending, GitProvider provider});

/// Keyed by the id of the comment. A new one has a temporary id.
class PendingComments extends Notifier<Map<String, PendingComment>> {
  PendingComments(this.id);

  final PullRequestId id;
  int _lastNew = 0;

  /// The ids of the new comments that were sent.
  final _sent = <String>{};

  /// What new comments that are on their way have to be changed to after that.
  final _changes = <String, String>{};

  @override
  Map<String, PendingComment> build() => ref.watch(_pendingProvider(id)).all;

  _Sender get _me => (
    pending: ref.read(_pendingProvider(id)),
    provider: ref.read(gitProviderProvider),
  );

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
  void edit(Comment comment, String text) {
    final changed = comment.copyWith(text: text);
    final pending = state[comment.id];
    if (pending?.kind != PendingKind.add) {
      return unawaited(_send(PendingKind.edit, changed));
    }
    if (pending!.error != null) {
      return unawaited(_send(PendingKind.add, changed));
    }
    // Sending it again now would post it twice.
    _changes[comment.id] = text;
    _put(
      _me.pending,
      PendingComment(PendingKind.add, changed, tries: pending.tries),
    );
  }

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
  void discard(String commentId) => _remove(_me.pending, commentId);

  /// Hides a comment until one of both answers is called. `delete` throws when
  /// the comment could not be deleted, and then it shows again.
  ({void Function() undo, Future<void> Function() delete}) hide(
    Comment comment,
  ) {
    final me = _me;
    _put(me.pending, PendingComment(PendingKind.delete, comment));
    return (
      undo: () => _remove(me.pending, comment.id),
      delete: () => _delete(comment, me),
    );
  }

  Future<void> _delete(Comment comment, _Sender from) async {
    try {
      await from.provider.deleteComment(id, comment.id);
    } on Object {
      _remove(from.pending, comment.id);
      rethrow;
    }
    _finish(
      from.pending,
      comment.id,
      (comments) => [
        for (final each in comments)
          each.id == comment.id ? each.copyWith(isDeleted: true) : each,
      ],
    );
  }

  Future<void> _send(PendingKind kind, Comment comment, {_Sender? from}) async {
    final me = from ?? _me;
    final (:pending, :provider) = me;
    final tries = pending.all[comment.id]?.tries;
    _put(pending, PendingComment(kind, comment, tries: tries));
    final isNew = kind == PendingKind.add;
    final older = tries == null ? _loadedIds() : tries.older;
    final pullRequest = pullRequestProvider(id);
    // The one that the user sees.
    final commit = ref.read(pullRequest.exists)
        ? ref.read(pullRequest).value?.commit
        : null;
    final Comment sent;
    try {
      final there = !isNew
          ? comment
          : tries == null
          ? null
          : _findSent(comment, tries, await provider.comments(id));
      sent = there == null
          ? await provider.addComment(
              id,
              comment.text,
              place: comment.replyTo == null ? comment.place : null,
              commit: commit,
              replyTo: comment.replyTo,
            )
          : isNew && there.text.trim() == comment.text.trim()
          ? there
          : await provider.editComment(id, there.id, comment.text);
    } on Object catch (error) {
      final change = _changes.remove(comment.id);
      if (error == newCommits) ref.invalidate(pullRequest);
      return _put(
        pending,
        PendingComment(
          kind,
          change == null ? comment : comment.copyWith(text: change),
          error: error,
          tries: isNew
              ? (texts: {...?tries?.texts, comment.text.trim()}, older: older)
              : null,
        ),
      );
    }
    if (isNew) _sent.add(sent.id);
    _finish(
      pending,
      comment.id,
      (comments) => isNew
          ? [
              for (final each in comments)
                if (each.id != sent.id) each,
              sent,
            ]
          : [
              for (final each in comments)
                each.id == sent.id
                    // The answer can be from before the user resolved it.
                    ? sent.copyWith(isResolved: each.isResolved)
                    : each,
            ],
    );
    if (_changes.remove(comment.id) case final change?
        when change.trim() != sent.text.trim()) {
      await _send(PendingKind.edit, sent.copyWith(text: change), from: me);
    }
  }

  /// The ids of all comments that have loaded, or null.
  Set<String>? _loadedIds() {
    final comments = commentsProvider(id);
    final loaded = ref.read(comments.exists) ? ref.read(comments).value : null;
    return loaded?.map((each) => each.id).toSet();
  }

  /// The new [comment] if it is among [comments] after all.
  Comment? _findSent(Comment comment, Tries tries, List<Comment> comments) {
    final (:texts, :older) = tries;
    // The user can have written the same before. The clocks can differ a bit.
    final since = comment.createdOn.subtract(const Duration(minutes: 5));
    return comments
        .where(
          (each) =>
              each.author.isMe &&
              !each.isDeleted &&
              !_sent.contains(each.id) &&
              (older == null
                  ? each.createdOn.isAfter(since)
                  : !older.contains(each.id)) &&
              each.replyTo == comment.replyTo &&
              // New commits can have moved its lines.
              each.place?.path == comment.place?.path &&
              texts.contains(each.text.trim()),
        )
        .firstOrNull;
  }

  void _put(_Pending of, PendingComment pending) =>
      _show(of, {...of.all, pending.comment.id: pending});

  void _remove(_Pending of, String commentId) =>
      _show(of, {...of.all}..remove(commentId));

  void _show(_Pending of, Map<String, PendingComment> all) {
    of.all = all;
    if (_isMine(of)) state = all;
  }

  bool _isMine(_Pending pending) =>
      identical(pending, ref.read(_pendingProvider(id)));

  void _finish(
    _Pending of,
    String commentId,
    List<Comment> Function(List<Comment> comments) change,
  ) {
    final comments = commentsProvider(id);
    // Without a screen that shows them, they load again anyway.
    if (ref.read(comments.exists)) {
      _isMine(of)
          ? ref.read(comments.notifier)._change(change)
          // Another user sees them now, for whom these are not their own.
          : ref.invalidate(comments);
    }
    _remove(of, commentId);
    // The list shows how many there are.
    ref.invalidate(pullRequestsProvider);
  }
}

/// The threads that the user is resolving (true) or opening again (false), by
/// the id of their first comment.
final resolvingProvider =
    NotifierProvider.family<Resolving, Map<String, bool>, PullRequestId>(
      Resolving.new,
    );

class Resolving extends Notifier<Map<String, bool>> {
  Resolving(this.id);

  final PullRequestId id;

  @override
  Map<String, bool> build() {
    ref.watch(userIdProvider);
    return const {};
  }

  /// Shows at once. Throws when it fails, and then it is as before. Does
  /// nothing while another one is on its way.
  Future<void> setResolved(String thread, {required bool isResolved}) async {
    if (state.isNotEmpty) return;
    final user = ref.read(userIdProvider);
    state = {thread: isResolved};
    try {
      await ref
          .read(gitProviderProvider)
          .setResolved(id, thread, isResolved: isResolved);
      final comments = commentsProvider(id);
      if (ref.read(comments.exists)) {
        ref
            .read(comments.notifier)
            ._change(
              (all) => [
                for (final each in all)
                  each.id == thread
                      ? each.copyWith(isResolved: isResolved)
                      : each,
              ],
            );
      }
    } on Object {
      // It is not the next user's problem.
      if (ref.read(userIdProvider) == user) rethrow;
    } finally {
      if (ref.read(userIdProvider) == user) state = const {};
    }
  }
}

/// All comments of a pull request with what the user is doing to them, or null
/// until they have loaded.
final threadsProvider = Provider.autoDispose
    .family<List<CommentThread>?, PullRequestId>((ref, id) {
      final comments = ref.watch(commentsProvider(id)).value;
      final pending = ref.watch(pendingCommentsProvider(id));
      final resolving = ref.watch(resolvingProvider(id));
      return comments == null
          ? null
          : buildThreads(comments, pending, resolving);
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

/// Texts that were not sent yet, to go on with later.
final draftsProvider = Provider(
  (ref) => ref.watch(unsentProvider).keep(Drafts, Drafts.new),
);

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
