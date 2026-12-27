import 'dart:typed_data';

import '../../core/models.dart';
import '../git_provider.dart';
import 'demo_data.dart';
import 'demo_files.dart';
import 'demo_images.dart';
import 'demo_people.dart';

/// Made-up pull requests, kept in memory. Never uses the network.
class DemoGitProvider implements GitProvider {
  DemoGitProvider({this.delay = Duration.zero, DateTime? now})
    : _start = now ?? DateTime.now();

  final DateTime _start;
  late final _data = buildDemoData(_start);

  /// How the pull requests are now, after what the user did.
  late final _pullRequests = {
    for (final DemoPullRequest(:pullRequest) in _data)
      pullRequest.id: pullRequest,
  };
  final _comments = <PullRequestId, List<Comment>>{};
  int _lastId = 0;

  /// How long every request takes.
  Duration delay;

  /// Makes the next request fail, once.
  GitFailure? nextFailure;

  /// Puts pull requests in a queue that takes a while, rather than merging them
  /// at once.
  bool hasMergeQueue = false;
  Duration queueTime = const Duration(seconds: 5);
  final _mergesAt = <PullRequestId, DateTime>{};

  /// Acts like a workspace without open pull requests.
  bool isEmpty = false;

  @override
  String get workspaceLabel => 'Demo data / $demoWorkspace';

  @override
  Future<List<PullRequest>> pullRequests(PullRequestTab tab) => _respond(() {
    if (isEmpty) return [];
    return [
      for (final pullRequest in _pullRequests.keys.toList().map(_current))
        if (pullRequest.state == PullRequestState.open &&
            switch (tab) {
              PullRequestTab.reviewing => pullRequest.reviewers.any(
                (r) => r.person.isMe && r.isAsked,
              ),
              PullRequestTab.mine => pullRequest.author.isMe,
              PullRequestTab.drafts => pullRequest.isDraft,
              PullRequestTab.all => true,
            })
          pullRequest,
    ]..sort((a, b) => b.createdOn.compareTo(a.createdOn));
  });

  @override
  Future<PullRequest> pullRequest(PullRequestId id) =>
      _respond(() => _current(id));

  @override
  Future<LineCounts> lineCounts(PullRequestId id) =>
      _respond(() => totalLines(_changedFiles(id)));

  @override
  Future<List<BuildResult>> builds(PullRequestId id) =>
      _respond(() => _demo(id).builds);

  @override
  Future<MergeChecks> mergeChecks(PullRequestId id) => _respond(() {
    final DemoPullRequest(:approvalsNeeded, :hasConflicts) = _demo(id);
    return (
      approvalsNeeded: approvalsNeeded,
      hasConflicts: hasConflicts,
      isBlocked: _current(id).isDraft,
    );
  });

  @override
  Future<Set<String>> conflictingFiles(PullRequestId id) =>
      _respond(() => _demo(id).conflicts.keys.toSet());

  @override
  Future<String> destinationDiff(Revision revision, ChangedFile file) =>
      _respond(() {
        final demo = _demo(revision.id);
        final path = file.oldPath ?? file.path;
        if (!demo.conflicts.containsKey(path)) return '';
        return _findFile(
          revision.id,
          file,
        ).destinationDiff(demo.conflicts[path]);
      });

  @override
  Future<List<ChangedFile>> changedFiles(Revision revision) =>
      _respond(() => _changedFiles(revision.id));

  @override
  Future<String> fileDiff(Revision revision, ChangedFile file) =>
      _respond(() => _findFile(revision.id, file).diff());

  @override
  Future<String> fileContent(Revision revision, ChangedFile file) =>
      _respond(() {
        if (file.change == FileChange.deleted) {
          throw const GitException(GitFailure.notFound);
        }
        return _findFile(revision.id, file).content;
      });

  @override
  Future<Uint8List> fileBytes(
    Revision revision,
    ChangedFile file,
    FileSide side,
  ) => _respond(() {
    if (!file.hasVersion(side)) throw const GitException(GitFailure.notFound);
    return _findFile(revision.id, file).bytesOf(side);
  });

  @override
  Future<Uint8List> repositoryFile(
    Revision revision,
    String path,
    FileSide side,
  ) => _respond(() {
    var isChanged = false;
    for (final demo in _demo(revision.id).files) {
      final file = demo.file;
      final now = side == FileSide.old ? file.oldPath ?? file.path : file.path;
      if (now == path && file.hasVersion(side)) return demo.bytesOf(side);
      isChanged |= file.path == path || file.oldPath == path;
    }
    return (isChanged ? null : unchangedFiles[path]) ??
        (throw const GitException(GitFailure.notFound));
  });

  @override
  Future<int> fileSize(
    Revision revision,
    ChangedFile file,
    FileSide side,
  ) async => (await fileBytes(revision, file, side)).length;

  @override
  Future<List<Comment>> comments(PullRequestId id) =>
      _respond(() => List.of(_commentsOf(id)));

  @override
  Future<Comment> addComment(
    PullRequestId id,
    String text, {
    CommentPlace? place,
    String? commit,
    String? replyTo,
  }) => _respond(() {
    if (commit != null && commit != _current(id).commit) throw newCommits;
    final parent = replyTo == null
        ? null
        // Also one that was deleted, while it has other replies.
        : _find(_commentsOf(id), (comment) => comment.id == replyTo);
    final comment = Comment(
      id: 'added ${++_lastId}',
      author: me,
      createdOn: DateTime.now(),
      text: text,
      replyTo: replyTo,
      place: parent?.place ?? place,
    );
    _changeComments(id, (comments) => comments.add(comment));
    return comment;
  });

  @override
  Future<Comment> editComment(
    PullRequestId id,
    String commentId,
    String text,
  ) => _respond(() {
    final edited = _findOwnComment(id, commentId).copyWith(text: text);
    _changeComments(
      id,
      (comments) =>
          comments[comments.indexWhere((c) => c.id == commentId)] = edited,
    );
    return edited;
  });

  @override
  Future<void> deleteComment(PullRequestId id, String commentId) =>
      _respond(() {
        final comment = _findOwnComment(id, commentId);
        _changeComments(id, (comments) {
          final index = comments.indexOf(comment);
          comments.any((c) => c.replyTo == commentId)
              ? comments[index] = comment.copyWith(text: '', isDeleted: true)
              : comments.removeAt(index);
        });
      });

  @override
  Future<void> setResolved(
    PullRequestId id,
    String commentId, {
    required bool isResolved,
  }) => _respond(() {
    final comment = _find(_commentsOf(id), (each) => each.id == commentId);
    if (comment.replyTo != null) {
      throw const GitException(GitFailure.noPermission);
    }
    _changeComments(
      id,
      (comments) => comments[comments.indexOf(comment)] = comment.copyWith(
        isResolved: isResolved,
      ),
    );
  });

  @override
  Future<void> setApproved(PullRequestId id, {required bool isApproved}) =>
      _respond(() {
        _pullRequests[id] = _findOpen(
          id,
        ).withMyApproval(isApproved: isApproved, me: me);
        if (!isApproved) _mergesAt.remove(id);
      });

  @override
  Future<void> decline(PullRequestId id) => _respond(() {
    _pullRequests[id] = _findOpen(
      id,
    ).copyWith(state: PullRequestState.declined);
    _mergesAt.remove(id);
  });

  @override
  Future<MergeResult> merge(PullRequestId id, MergeChoices choices) => _respond(
    () {
      final pullRequest = _findOpen(id);
      final missing = (_demo(id).approvalsNeeded ?? 0) - pullRequest.approvals;
      if (pullRequest.isDraft) {
        throw const GitException(
          GitFailure.refused,
          'This is a draft. Mark it as ready before merging.',
        );
      }
      if (_demo(id).hasConflicts) {
        throw const GitException(
          GitFailure.refused,
          'There are merge conflicts. Resolve them before merging.',
        );
      }
      if (missing > 0) {
        throw GitException(
          GitFailure.refused,
          missing == 1
              ? '1 more approval is needed before merging.'
              : '$missing more approvals are needed before merging.',
        );
      }
      if (hasMergeQueue) {
        _mergesAt[id] = DateTime.now().add(queueTime);
        return MergeResult.queued;
      }
      _pullRequests[id] = pullRequest.copyWith(state: PullRequestState.merged);
      return MergeResult.merged;
    },
  );

  @override
  Future<void> editPullRequest(
    PullRequestId id, {
    required String title,
    required String description,
  }) => _respond(() {
    _pullRequests[id] = _findOpen(
      id,
    ).copyWith(title: title, description: description);
  });

  @override
  Future<void> setDraft(PullRequestId id, {required bool isDraft}) =>
      _respond(() {
        _pullRequests[id] = _findOpen(id).copyWith(isDraft: isDraft);
        if (isDraft) _mergesAt.remove(id);
      });

  PullRequest _current(PullRequestId id) {
    final pullRequest = _pullRequests[id];
    if (pullRequest == null) throw const GitException(GitFailure.notFound);
    if (_mergesAt[id]?.isBefore(DateTime.now()) ?? false) {
      _mergesAt.remove(id);
      _pullRequests[id] = pullRequest.copyWith(state: PullRequestState.merged);
    }
    return _pullRequests[id]!;
  }

  PullRequest _findOpen(PullRequestId id) {
    final pullRequest = _current(id);
    if (pullRequest.state == PullRequestState.open) return pullRequest;
    throw const GitException(
      GitFailure.refused,
      'This pull request is no longer open.',
    );
  }

  List<Comment> _commentsOf(PullRequestId id) {
    final demo = _demo(id);
    return _comments[id] ??= demo.comments(demo.files, _start);
  }

  void _changeComments(
    PullRequestId id,
    void Function(List<Comment> comments) change,
  ) {
    final comments = _commentsOf(id);
    change(comments);
    _pullRequests[id] = _current(
      id,
    ).copyWith(commentCount: comments.where((c) => !c.isDeleted).length);
  }

  Comment _findOwnComment(PullRequestId id, String commentId) {
    final comment = _find(
      _commentsOf(id),
      (comment) => comment.id == commentId && !comment.isDeleted,
    );
    return comment.author.isMe
        ? comment
        : throw const GitException(GitFailure.noPermission);
  }

  List<ChangedFile> _changedFiles(PullRequestId id) => [
    for (final demo in _demo(id).files) demo.file,
  ];

  DemoFile _findFile(PullRequestId id, ChangedFile file) =>
      _find(_demo(id).files, (demo) => demo.file.path == file.path);

  DemoPullRequest _demo(PullRequestId id) =>
      _find(_data, (demo) => demo.pullRequest.id == id);

  static T _find<T>(List<T> all, bool Function(T) test) => all.firstWhere(
    test,
    orElse: () => throw const GitException(GitFailure.notFound),
  );

  Future<T> _respond<T>(T Function() answer) async {
    final failure = nextFailure;
    nextFailure = null;
    if (delay > Duration.zero) await Future<void>.delayed(delay);
    if (failure != null) throw GitException(failure);
    return answer();
  }
}
