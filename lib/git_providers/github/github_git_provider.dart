import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../../core/conflicts.dart';
import '../../core/diff.dart';
import '../../core/models.dart';
import '../diff_files.dart';
import '../git_provider.dart';
import '../open_pull_requests.dart';
import '../site_api.dart';
import 'github_api.dart';
import 'github_mapping.dart';
import 'github_queries.dart' as queries;

/// Pull requests of github.com.
class GitHubGitProvider implements GitProvider {
  GitHubGitProvider(
    this._api, {
    required String me,
    required this.repositories,
    this.mergeCheckDelay = const Duration(seconds: 2),
  }) : _mapping = GitHubMapping(me: me);

  final GitHubApi _api;
  final GitHubMapping _mapping;

  /// The ones that the user follows, such as `acme-pay/billing-api`.
  final List<String> repositories;

  /// How long to wait before asking again whether there are conflicts.
  final Duration mergeCheckDelay;

  late final _open = OpenPullRequests(repositories, _openIn);

  /// The last pull request whose files were loaded.
  _Files? _files;

  /// Every comment that was loaded, by its id. The first one of a thread has
  /// the id that GitHub gave the thread.
  final _comments = <String, ({Comment comment, String? thread})>{};

  @override
  String get workspaceLabel =>
      ['GitHub', ?repositories.firstOrNull?.split('/').first].join(' / ');

  @override
  Future<List<PullRequest>> pullRequests(PullRequestTab tab) => _open.of(tab);

  Future<List<PullRequest>> _openIn(String repository) async {
    final [owner, name] = repository.split('/');
    final found = await _all(
      queries.openPullRequests,
      {'owner': owner, 'name': name},
      (data) {
        final open = (data['repository'] as Json?)?['pullRequests'] as Json?;
        // Details can be missing, but no pull request without a word.
        if (open == null || (open['nodes'] as List).contains(null)) {
          throw const GitException(GitFailure.noPermission);
        }
        return open;
      },
      allowsGaps: true,
    );
    final asked = !found.any(_mapping.waitsForTeam)
        ? const <Object?>{}
        : {
            for (final each in await _all(queries.askedForReview, {
              'search': 'is:pr is:open review-requested:@me repo:$repository',
            }, (data) => data['search']))
              each['id'],
          };
    return [
      for (final json in found)
        _mapping.pullRequest(
          repository,
          json,
          isAskedAsTeam: asked.contains(json['id']),
        ),
    ];
  }

  @override
  Future<PullRequest> pullRequest(PullRequestId id) async =>
      _mapping.pullRequest(
        id.repository,
        await _about(id, queries.pullRequest, allowsGaps: true),
      );

  @override
  Future<LineCounts> lineCounts(PullRequestId id) async {
    final json = await _about(id, queries.lineCounts);
    return (added: json['additions'] as int, removed: json['deletions'] as int);
  }

  @override
  Future<List<BuildResult>> builds(PullRequestId id) async => [
    for (final json in await _allAbout(
      id,
      queries.builds,
      // Null when there are no builds.
      (it) => (it['statusCheckRollup'] as Json?)?['contexts'] ?? _nothing,
    ))
      ?GitHubMapping.build(json),
  ];

  @override
  Future<MergeChecks> mergeChecks(PullRequestId id) async {
    // GitHub starts looking for conflicts only when somebody asks.
    for (var i = 0; ; i++) {
      final json = await _about(id, queries.mergeChecks, allowsGaps: true);
      if (json['mergeable'] != 'UNKNOWN' || i == 3) {
        return GitHubMapping.mergeChecks(json);
      }
      await Future<void>.delayed(mergeCheckDelay);
    }
  }

  /// GitHub does not tell which files have conflicts, so this compares the
  /// changes of both branches.
  @override
  Future<Set<String>> conflictingFiles(PullRequestId id) async {
    final files = await _loadFiles(id);
    final theirs = await _destinationFiles(files);
    return {
      for (final our in files.answers.values)
        if (theirs[GitHubMapping.oldPathOf(our) ?? our['filename']]
            case final their? when _areInConflict(our, their))
          our['filename'] as String,
    };
  }

  static bool _areInConflict(Json our, Json their) {
    final isGone = our['status'] == 'removed';
    if (isGone || their['status'] == 'removed') {
      return our['status'] != their['status'];
    }
    // Both made the same change.
    if (our['sha'] == their['sha']) return false;
    // Only the name changed in one of them.
    if (our['changes'] == 0 && our['status'] == 'renamed' ||
        their['changes'] == 0 && their['status'] == 'renamed') {
      return false;
    }
    final ours = GitHubMapping.diffOf(our),
        others = GitHubMapping.diffOf(their);
    if (ours == null || others == null) return true;
    final diff = FileDiff.parse(ours);
    return diff.isBinary ||
        findConflicts(diff, FileDiff.parse(others)).all.isNotEmpty;
  }

  @override
  Future<String> destinationDiff(Revision revision, ChangedFile file) async {
    final theirs = await _destinationFiles(await _filesOf(revision));
    final their = theirs[file.oldPath ?? file.path];
    if (their == null) return '';
    return GitHubMapping.diffOf(their) ?? (throw const TooLargeException());
  }

  /// What the destination branch changed since the branches parted, by the path
  /// that a file had then.
  Future<Map<String, Json>> _destinationFiles(_Files files) async =>
      files.destination ??= await () async {
        final json = await _api.object(
          _repository(
            files.revision.id,
            [
              'compare',
              '${files.revision.commit}...${files.destinationBranch}',
            ],
            {'per_page': '1'},
          ),
        );
        final changed = (json['files'] as List? ?? []).cast<Json>();
        // GitHub gives no more, and a conflict in the others would not show.
        if (changed.length >= 300) throw const TooLargeException();
        return {
          for (final each in changed)
            GitHubMapping.oldPathOf(each) ?? each['filename'] as String: each,
        };
      }();

  @override
  Future<List<ChangedFile>> changedFiles(Revision revision) async =>
      (await _loadFiles(revision.id, commit: revision.commit)).files;

  /// Fails when the source branch is no longer at [commit].
  Future<_Files> _loadFiles(PullRequestId id, {String? commit}) async {
    final loadingFiles = _api.list(_rest(id, ['files'], {'per_page': '100'}))
      ..ignore();
    final {
      'head': {'sha': String head},
      'base': {'sha': String base, 'ref': String branch},
      'changed_files': int count,
    } = await _api.object(
      _rest(id),
    );
    final answers = await loadingFiles;
    // GitHub lists no more, and the others must not go unnoticed.
    if (answers.length >= 3000 && count > answers.length) {
      throw GitException(
        GitFailure.tooLarge,
        'This changes $count files, and GitHub lists only ${answers.length}.',
      );
    }
    // The list says which commit it is from, but not at deleted files. Without
    // others, the commit must still be the same after loading the list.
    final listed = {
      for (final each in answers)
        if (each['status'] != 'removed')
          Uri.parse(each['contents_url'] as String).queryParameters['ref'],
    };
    if (listed.isEmpty) {
      final now = await _api.object(_rest(id));
      listed.add((now['head'] as Json)['sha'] as String);
    }
    if (listed.any((each) => each != head) ||
        commit != null && commit != head) {
      throw const GitException(GitFailure.conflict);
    }
    return _files = _Files(
      revision: (id: id, commit: head),
      base: base,
      destinationBranch: branch,
      files: answers.map(GitHubMapping.changedFile).toList(),
      answers: {for (final each in answers) each['filename'] as String: each},
    );
  }

  Future<_Files> _filesOf(Revision revision) async {
    final loaded = _files;
    return loaded != null && loaded.revision == revision
        ? loaded
        : await _loadFiles(revision.id, commit: revision.commit);
  }

  @override
  Future<String> fileDiff(Revision revision, ChangedFile file) async {
    final files = await _filesOf(revision);
    final json = files.answers[file.path];
    if (json == null) throw const GitException(GitFailure.notFound);
    if (GitHubMapping.diffOf(json) case final diff?) return diff;
    // Too large for the list of files, but it can still be in the whole diff.
    final all = await _api.text(
      _repository(revision.id, [
        'compare',
        '${files.base}...${revision.commit}',
      ]),
      accept: GitHubApi.asDiff,
    );
    return splitDiff(all)[file.path] ?? (throw const TooLargeException());
  }

  @override
  Future<String> fileContent(Revision revision, ChangedFile file) async {
    final json = (await _filesOf(revision)).answers[file.path];
    // A submodule is only a commit of another repository.
    if (json case {'blob_url': null, 'sha': final String commit}) {
      return 'Subproject commit $commit\n';
    }
    return _api.text(
      await _contentOf(revision, file, FileSide.now),
      accept: GitHubApi.asFile,
    );
  }

  @override
  Future<Uint8List> fileBytes(
    Revision revision,
    ChangedFile file,
    FileSide side,
  ) async => _api.bytes(
    await _contentOf(revision, file, side),
    accept: GitHubApi.asFile,
  );

  @override
  Future<Uint8List> repositoryFile(
    Revision revision,
    String path,
    FileSide side,
  ) async => _api.bytes(
    _content(revision, path, await _commitOf(revision, side)),
    accept: GitHubApi.asFile,
  );

  @override
  Future<int> fileSize(
    Revision revision,
    ChangedFile file,
    FileSide side,
  ) async {
    final [owner, name] = revision.id.repository.split('/');
    final commit = await _commitOf(revision, side);
    final json = await _api.query(queries.fileSize, {
      'owner': owner,
      'name': name,
      'file': '$commit:${_pathOf(file, side)}',
    });
    final found = (json['repository'] as Json)['object'] as Json?;
    return found?['byteSize'] as int? ??
        (throw const GitException(GitFailure.notFound));
  }

  static String _pathOf(ChangedFile file, FileSide side) {
    if (!file.hasVersion(side)) throw const GitException(GitFailure.notFound);
    return side == FileSide.old ? file.oldPath ?? file.path : file.path;
  }

  Future<Uri> _contentOf(
    Revision revision,
    ChangedFile file,
    FileSide side,
  ) async {
    final path = _pathOf(file, side);
    return _content(revision, path, await _commitOf(revision, side));
  }

  /// Also has the commits of a fork, once there is a pull request for them.
  static Uri _content(Revision revision, String path, String commit) =>
      _repository(
        revision.id,
        ['contents', ...path.split('/')],
        {'ref': commit},
      );

  /// The latest commit, or the one where the branches parted.
  Future<String> _commitOf(Revision revision, FileSide side) async {
    if (side == FileSide.now) return revision.commit;
    final files = await _filesOf(revision);
    return files.parted ??= await () async {
      final json = await _api.object(
        _repository(
          revision.id,
          ['compare', '${files.base}...${revision.commit}'],
          // The changed files are on the first page only, and not needed.
          {'per_page': '1', 'page': '2'},
        ),
      );
      return (json['merge_base_commit'] as Json)['sha'] as String;
    }();
  }

  @override
  Future<List<Comment>> comments(PullRequestId id) async {
    final (onPullRequest, reviews, threads) =
        await (
          _allAbout(id, queries.comments, (it) => it['comments']),
          _allAbout(id, queries.reviews, (it) => it['reviews']),
          _allAbout(id, queries.threads, (it) => it['reviewThreads']),
        ).wait.onError<ParallelWaitError>(
          (error, _) => throw switch (error.errors) {
            (final AsyncError first, _, _) ||
            (_, final AsyncError first, _) ||
            (_, _, final AsyncError first) => first.error,
            _ => error,
          },
        );
    final inFiles = await Future.wait(threads.map(_commentsOf));
    final all = [
      for (final each in onPullRequest)
        _mapping.comment(
          each,
          id: GitHubMapping.issueCommentId(each['fullDatabaseId']),
        ),
      for (final each in reviews)
        if (each['state'] != 'PENDING' &&
            GitHubMapping.textOf(each['body']).trim().isNotEmpty)
          _mapping.comment(
            each,
            id: GitHubMapping.reviewId(each['fullDatabaseId']),
            // GitHub keeps it.
            canBeDeleted: false,
          ),
      ...inFiles.expand((each) => each),
    ];
    // Unlike the usual sorting, this leaves answers from the same second behind
    // what they answer.
    mergeSort(all, compare: (a, b) => a.createdOn.compareTo(b.createdOn));
    for (final each in all) {
      _comments[each.id] = (comment: each, thread: _comments[each.id]?.thread);
    }
    for (final (index, each) in inFiles.indexed) {
      if (each.firstOrNull case final first?) {
        _comments[first.id] = (
          comment: first,
          thread: threads[index]['id'] as String,
        );
      }
    }
    return all;
  }

  Future<List<Comment>> _commentsOf(Json thread) async {
    final first = thread['comments'] as Json;
    final info = first['pageInfo'] as Json;
    return _mapping.thread(thread, [
      ...GitHubMapping.nodesOf(first),
      if (info['hasNextPage'] == true)
        ...await _all(
          queries.threadComments,
          {'thread': thread['id']},
          (data) => (data['node'] as Json?)?['comments'],
          after: info['endCursor'] as String,
        ),
    ]);
  }

  /// What is known about a comment. Loads them all when it is a new one.
  Future<({Comment comment, String? thread})> _find(
    PullRequestId id,
    String commentId, {
    bool needsThread = false,
  }) async {
    ({Comment comment, String? thread})? known() =>
        switch (_comments[commentId]) {
          final found? when !needsThread || found.thread != null => found,
          _ => null,
        };
    if (known() == null) await comments(id);
    return known() ?? (throw const GitException(GitFailure.notFound));
  }

  @override
  Future<Comment> addComment(
    PullRequestId id,
    String text, {
    CommentPlace? place,
    String? commit,
    String? replyTo,
  }) async {
    if (replyTo != null) {
      await _latestForComment(id);
      final (:comment, :thread) = await _find(id, replyTo, needsThread: true);
      final answer = await _mutate(queries.reply, {
        'thread': thread,
        'body': text,
      });
      final json =
          (answer['addPullRequestReviewThreadReply'] as Json)['comment']
              as Json;
      return _added(
        GitHubMapping.codeCommentId(json['fullDatabaseId']),
        json['createdAt'],
        text,
        place: comment.place,
        replyTo: replyTo,
      );
    }
    if (place == null) {
      final json = await _changeJson('POST', _onIssue(id, ['comments']), {
        'body': text,
      });
      return _added(
        GitHubMapping.issueCommentId(json['id']),
        json['created_at'],
        text,
        canBeAnswered: false,
      );
    }
    final latest = await _latestForComment(id);
    if (commit != null && commit != latest) throw newCommits;
    final json = await _changeJson('POST', _rest(id, ['comments']), {
      'body': text,
      'commit_id': latest,
      ...GitHubMapping.placeFor(place),
    });
    return _added(
      GitHubMapping.codeCommentId(json['id']),
      json['created_at'],
      text,
      place: place,
    );
  }

  /// The latest commit. Fails when the user has started a review on GitHub's
  /// website, because a comment in a file could become a part of it, and nobody
  /// else would see it.
  Future<String> _latestForComment(PullRequestId id) async {
    final now = await _about(id, queries.beforeComment);
    if ((now['reviews'] as Json)['totalCount'] != 0) {
      throw const GitException(
        GitFailure.refused,
        'You have started a review on GitHub. Submit or discard it there '
        'first, so that others can see your comment.',
      );
    }
    return now['headRefOid'] as String;
  }

  Comment _added(
    String commentId,
    Object? createdOn,
    String text, {
    CommentPlace? place,
    String? replyTo,
    bool canBeAnswered = true,
  }) {
    final comment = Comment(
      id: commentId,
      author: Person(id: _mapping.me, name: 'You', isMe: true),
      createdOn: DateTime.parse(createdOn as String),
      text: text,
      place: place,
      replyTo: replyTo,
      canBeAnswered: canBeAnswered,
    );
    _comments[commentId] = (comment: comment, thread: null);
    return comment;
  }

  @override
  Future<Comment> editComment(
    PullRequestId id,
    String commentId,
    String text,
  ) async {
    final (:comment, :thread) = await _find(id, commentId);
    final isReview = commentId.startsWith(GitHubMapping.reviewId(''));
    await _changeJson(isReview ? 'PUT' : 'PATCH', _commentUrl(id, commentId), {
      'body': text,
    });
    final changed = comment.copyWith(text: text);
    _comments[commentId] = (comment: changed, thread: thread);
    return changed;
  }

  @override
  Future<void> deleteComment(PullRequestId id, String commentId) =>
      _change('DELETE', _commentUrl(id, commentId));

  static Uri _commentUrl(PullRequestId id, String commentId) {
    final [kind, number] = commentId.split(':');
    return switch (kind) {
      'issue' => _repository(id, ['issues', 'comments', number]),
      'code' => _repository(id, ['pulls', 'comments', number]),
      _ => _rest(id, ['reviews', number]),
    };
  }

  @override
  Future<void> setResolved(
    PullRequestId id,
    String commentId, {
    required bool isResolved,
  }) async {
    final (:comment, :thread) = await _find(id, commentId, needsThread: true);
    await _mutate(isResolved ? queries.resolve : queries.unresolve, {
      'thread': thread,
    });
    _comments[commentId] = (
      comment: comment.copyWith(isResolved: isResolved),
      thread: thread,
    );
  }

  @override
  Future<void> setApproved(PullRequestId id, {required bool isApproved}) async {
    if (isApproved) {
      await _change('POST', _rest(id, ['reviews']), {'event': 'APPROVE'});
      return;
    }
    // An approval cannot be deleted, only dismissed.
    final now = await _about(id, queries.current, allowsGaps: true);
    for (final review in GitHubMapping.nodesOf(
      now['latestOpinionatedReviews'],
    )) {
      if (review['state'] == 'APPROVED' &&
          _mapping.person(review['author'] as Json?).isMe) {
        await _change(
          'PUT',
          _rest(id, ['reviews', '${review['fullDatabaseId']}', 'dismissals']),
          {'message': 'Took back the approval.', 'event': 'DISMISS'},
        );
      }
    }
  }

  @override
  Future<void> decline(PullRequestId id) =>
      _change('PATCH', _rest(id), {'state': 'closed'});

  @override
  Future<MergeResult> merge(PullRequestId id, MergeChoices choices) async {
    final now = await _about(id, queries.current, allowsGaps: true);
    final commit = now['headRefOid'] as String;
    if (now['isMergeQueueEnabled'] == true) {
      await _mutate(queries.enqueue, {'id': now['id'], 'commit': commit});
      return MergeResult.queued;
    }
    final [title, ...rest] = (choices.message ?? '').split('\n');
    await _change('PUT', _rest(id, ['merge']), {
      'merge_method': GitHubMapping.mergeMethod(choices.strategy),
      'sha': commit,
      if (choices.message != null) ...{
        'commit_title': title,
        'commit_message': rest.join('\n').trim(),
      },
    });
    // Many repositories are set to do this on their own, but not for forks.
    final deletesItself =
        (now['repository'] as Json)['deleteBranchOnMerge'] == true &&
        now['isCrossRepository'] != true;
    final branch = (now['headRef'] as Json?)?['id'];
    if (choices.deletesSourceBranch && !deletesItself && branch != null) {
      try {
        await _mutate(queries.deleteBranch, {'branch': branch});
      } on GitException {
        // It is merged, so this must not look like a failure. The branch can
        // belong to somebody else.
      }
    }
    return MergeResult.merged;
  }

  @override
  Future<void> editPullRequest(
    PullRequestId id, {
    required String title,
    required String description,
  }) => _change('PATCH', _rest(id), {'title': title, 'body': description});

  @override
  Future<void> setDraft(PullRequestId id, {required bool isDraft}) async {
    final now = await _about(id, queries.current, allowsGaps: true);
    if (now['isDraft'] == isDraft) return;
    await _mutate(isDraft ? queries.toDraft : queries.toReady, {
      'id': now['id'],
    });
  }

  /// What a query of one pull request gives.
  Future<Json> _about(
    PullRequestId id,
    String document, {
    String? after,
    bool allowsGaps = false,
  }) async {
    final [owner, name] = id.repository.split('/');
    final data = await _api.query(document, {
      'owner': owner,
      'name': name,
      'number': id.number,
      'after': ?after,
    }, allowsGaps: allowsGaps);
    return (data['repository'] as Json?)?['pullRequest'] as Json? ??
        (throw const GitException(GitFailure.notFound));
  }

  static const _nothing = {
    'nodes': <Json>[],
    'pageInfo': {'hasNextPage': false},
  };

  /// Everything in a list of one pull request.
  Future<List<Json>> _allAbout(
    PullRequestId id,
    String document,
    Object? Function(Json pullRequest) list,
  ) => _pages((after) async => list(await _about(id, document, after: after)));

  Future<List<Json>> _all(
    String document,
    Json variables,
    Object? Function(Json data) list, {
    String? after,
    bool allowsGaps = false,
  }) => _pages(
    (after) async => list(
      await _api.query(document, {
        ...variables,
        'after': ?after,
      }, allowsGaps: allowsGaps),
    ),
    after: after,
  );

  static Future<List<Json>> _pages(
    Future<Object?> Function(String? after) load, {
    String? after,
  }) async {
    final all = <Json>[];
    do {
      final page = await load(after) as Json?;
      if (page == null) throw const GitException(GitFailure.notFound);
      all.addAll(GitHubMapping.nodesOf(page));
      final info = page['pageInfo'] as Json;
      after = info['hasNextPage'] == true ? info['endCursor'] as String : null;
    } while (after != null);
    return all;
  }

  /// Sends something that changes the list.
  Future<SiteAnswer> _change(String method, Uri url, [Json? body]) =>
      _api.change(method, url, body).whenComplete(_open.forget);

  Future<Json> _changeJson(String method, Uri url, Json body) async =>
      jsonDecode((await _change(method, url, body)).body) as Json;

  /// The same for changes that only the GraphQL API has.
  Future<Json> _mutate(String document, Json variables) =>
      _api.query(document, variables).whenComplete(_open.forget);

  static Uri _repository(PullRequestId id, List<String> path, [Json? query]) =>
      GitHubApi.url(['repos', ...id.repository.split('/'), ...path], query);

  static Uri _rest(
    PullRequestId id, [
    List<String> path = const [],
    Json? query,
  ]) => _repository(id, ['pulls', '${id.number}', ...path], query);

  /// GitHub sees a pull request as an issue too.
  static Uri _onIssue(PullRequestId id, List<String> path) =>
      _repository(id, ['issues', '${id.number}', ...path]);
}

/// What is known about the changed files of a pull request.
class _Files {
  _Files({
    required this.revision,
    required this.base,
    required this.destinationBranch,
    required this.files,
    required this.answers,
  });

  final Revision revision;

  /// The commit of the destination branch that GitHub compares with.
  final String base;
  final String destinationBranch;
  final List<ChangedFile> files;

  /// What GitHub said about each file, by its path.
  final Map<String, Json> answers;

  /// The commit where the branches parted. Null until somebody needs it.
  String? parted;

  /// See [GitHubGitProvider._destinationFiles]. Null until somebody needs it.
  Map<String, Json>? destination;
}
