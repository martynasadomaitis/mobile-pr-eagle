import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import '../../core/models.dart';
import '../git_provider.dart';
import 'bitbucket_api.dart';
import 'bitbucket_mapping.dart';
import 'diff_files.dart';
import 'mentions.dart';

/// Pull requests of Bitbucket Cloud.
class BitbucketGitProvider implements GitProvider {
  BitbucketGitProvider(
    this._api, {
    required String me,
    required this.repositories,
    this.mergeCheckDelay = const Duration(seconds: 2),
  }) : _mapping = BitbucketMapping(me: me, mentions: Mentions());

  final BitbucketApi _api;
  final BitbucketMapping _mapping;

  /// The ones that the user follows, such as `acme-pay/billing-api`.
  final List<String> repositories;

  /// How long to wait before asking again whether a merge is done.
  final Duration mergeCheckDelay;

  /// Shared by all tabs, which load at the same time.
  Future<List<PullRequest>>? _loadingOpen;

  /// The last pull request whose files were loaded.
  _Files? _files;

  @override
  String get workspaceLabel =>
      ['Bitbucket', ?repositories.firstOrNull?.split('/').first].join(' / ');

  @override
  Future<List<PullRequest>> pullRequests(PullRequestTab tab) async {
    final loading = _loadingOpen ??= _loadOpen();
    final List<PullRequest> open;
    try {
      open = await loading;
    } finally {
      if (identical(loading, _loadingOpen)) _loadingOpen = null;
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

  Future<List<PullRequest>> _loadOpen() async {
    final fields = [
      'next',
      for (final field in BitbucketMapping.pullRequestFields) 'values.$field',
    ];
    final loaded = await Future.wait(
      repositories.map((repository) async {
        final path = ['repositories', ...repository.split('/'), 'pullrequests'];
        try {
          return [
            for (final json in await _api.list(
              BitbucketApi.url(path, {
                'state': 'OPEN',
                'pagelen': '50',
                'fields': fields.join(','),
              }),
            ))
              _mapping.pullRequest(repository, json),
          ];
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
      }),
    );
    return loaded.expand((each) => each).toList()
      ..sort((a, b) => b.createdOn.compareTo(a.createdOn));
  }

  @override
  Future<PullRequest> pullRequest(PullRequestId id) async {
    final json = await _api.object(
      _url(id, [], {
        'fields': [
          ...BitbucketMapping.pullRequestFields,
          'description',
          'rendered.description.html',
        ].join(','),
      }),
    );
    return _mapping.pullRequest(id.repository, json);
  }

  @override
  Future<MergeChecks> mergeChecks(PullRequestId id) async {
    // One in a merge queue has only that check, so nothing else is known.
    var isComplete = false;
    int? approvalsNeeded;
    bool? hasConflicts;
    var isBlocked = false;
    for (final check in await _api.list(
      _url(id, ['mergeability', 'checks'], {'pagelen': '100'}),
    )) {
      if (check['type'] == 'git_mergeability_check') {
        isComplete = true;
        hasConflicts = switch ((check['status'], check['reason'])) {
          ('PASSED', _) => false,
          ('FAILED', 'conflicts') => true,
          _ => null,
        };
      } else if (check['requirement'] case {
        'minimum_approvals': final int needed,
      }) {
        // Several rules can ask for approvals.
        approvalsNeeded = math.max(approvalsNeeded ?? 0, needed);
      } else if (check['blocking'] == true) {
        isBlocked = true;
      }
    }
    return (
      approvalsNeeded: isComplete ? approvalsNeeded ?? 0 : null,
      hasConflicts: hasConflicts,
      isBlocked: isBlocked,
    );
  }

  @override
  Future<Set<String>> conflictingFiles(PullRequestId id) async => {
    for (final conflict in await _api.list(_url(id, ['conflicts'])))
      ?conflict['path'] as String?,
  };

  @override
  Future<String> destinationDiff(Revision revision, ChangedFile file) async {
    final comparison = await _comparisonOf(revision);
    final diff = await _api.text(
      comparison.destinationDiff(file.oldPath ?? file.path),
    );
    return splitDiff(diff).values.firstOrNull ?? '';
  }

  @override
  Future<LineCounts> lineCounts(PullRequestId id) async {
    final files = await _diffStat(await _compare(id), [
      'values.lines_added',
      'values.lines_removed',
    ]);
    return files.map(BitbucketMapping.linesOf).fold<LineCounts>(
      (added: 0, removed: 0),
      (sum, lines) => (
        added: sum.added + lines.added,
        removed: sum.removed + lines.removed,
      ),
    );
  }

  @override
  Future<List<BuildResult>> builds(PullRequestId id) async => [
    for (final json in await _api.list(
      _url(
        id,
        ['statuses'],
        {
          'pagelen': '100',
          'fields': 'next,values.key,values.name,values.state',
        },
      ),
    ))
      BitbucketMapping.build(json),
  ];

  @override
  Future<List<ChangedFile>> changedFiles(Revision revision) async =>
      (await _loadFiles(revision)).files;

  Future<_Files> _loadFiles(Revision revision) async {
    final comparison = await _compare(revision.id, commit: revision.commit);
    final loadingDiffs = _allDiffs(comparison)..ignore();
    final files = await _diffStat(comparison, [
      'values.lines_added',
      'values.lines_removed',
      'values.old.path',
      'values.old.attributes',
      'values.old.links.self.href',
      'values.new.path',
      'values.new.attributes',
    ]);
    final diffs = await loadingDiffs;
    final changed = [
      for (final json in files)
        BitbucketMapping.changedFile(
          json,
          diff: (path) => diffs[path],
          commit: revision.commit,
        ),
    ];
    return _files = (
      revision: revision,
      comparison: comparison,
      files: changed,
      diffs: diffs,
      oldAddresses: {
        for (final (index, file) in changed.indexed)
          file.path: ?BitbucketMapping.oldAddress(files[index]),
      },
    );
  }

  /// What changed in every file, by path. Empty when that is too much for one
  /// answer. Each file then needs its own request. Other failures must not count
  /// as that, because all files would look unreviewed.
  Future<Map<String, String>> _allDiffs(_Comparison comparison) async {
    try {
      return splitDiff(
        await _api.text(comparison.url('diff'), limit: 3 * 1024 * 1024),
      );
    } on TooLargeException {
      return {};
    }
  }

  @override
  Future<String> fileDiff(Revision revision, ChangedFile file) async {
    final loaded = _files;
    if (loaded != null && loaded.revision == revision) {
      if (loaded.diffs[file.path] case final diff?) return diff;
    }
    final diff = await _api.text(
      (await _comparisonOf(revision)).url('diff', {
        // Without the old path, a renamed file would look like a new one.
        'path': [?file.oldPath, file.path],
      }),
    );
    return splitDiff(diff)[file.path] ?? '';
  }

  @override
  Future<String> fileContent(Revision revision, ChangedFile file) async {
    return _api.text(await _addressOf(revision, file, FileSide.now));
  }

  @override
  Future<Uint8List> fileBytes(
    Revision revision,
    ChangedFile file,
    FileSide side,
  ) async => _api.bytes(await _addressOf(revision, file, side));

  @override
  Future<Uint8List> repositoryFile(
    Revision revision,
    String path,
    FileSide side,
  ) async {
    if (side == FileSide.now) {
      return _api.bytes((await _comparisonOf(revision)).sourceFile(path));
    }
    // Any changed file tells at which commit the old ones are.
    final known = (await _filesOf(revision)).oldAddresses.values.firstOrNull;
    if (known == null) throw const GitException(GitFailure.notFound);
    return _api.bytes(
      known.replace(
        pathSegments: [...known.pathSegments.take(6), ...path.split('/')],
      ),
    );
  }

  @override
  Future<int> fileSize(
    Revision revision,
    ChangedFile file,
    FileSide side,
  ) async {
    final address = await _addressOf(revision, file, side);
    final about = await _api.object(
      address.replace(queryParameters: {'format': 'meta', 'fields': 'size'}),
    );
    return about['size'] as int;
  }

  /// Where the content of a file is.
  Future<Uri> _addressOf(
    Revision revision,
    ChangedFile file,
    FileSide side,
  ) async {
    if (!file.hasVersion(side)) throw const GitException(GitFailure.notFound);
    if (side == FileSide.old) {
      // The commit where the branches parted. Nothing else tells which it is.
      return (await _filesOf(revision)).oldAddresses[file.path] ??
          (throw const GitException(GitFailure.notFound));
    }
    return (await _comparisonOf(revision)).sourceFile(file.path);
  }

  Future<_Files> _filesOf(Revision revision) async {
    final loaded = _files;
    return loaded != null && loaded.revision == revision
        ? loaded
        : await _loadFiles(revision);
  }

  Future<_Comparison> _comparisonOf(Revision revision) async {
    final loaded = _files;
    return loaded != null && loaded.revision == revision
        ? loaded.comparison
        : await _compare(revision.id, commit: revision.commit);
  }

  /// Asks which commits the pull request compares now. Fails when the source
  /// branch is no longer at [commit].
  Future<_Comparison> _compare(PullRequestId id, {String? commit}) async {
    final answer = await _api.send('GET', _url(id, ['diffstat']));
    final comparison = _Comparison(answer.location!);
    if (commit != null && !_isSame(commit, comparison.sourceCommit)) {
      throw const GitException(GitFailure.conflict);
    }
    return comparison;
  }

  /// Bitbucket gives some commits in full and others shortened.
  static bool _isSame(String commit, String other) =>
      commit.startsWith(other) || other.startsWith(commit);

  Future<List<Json>> _diffStat(_Comparison comparison, List<String> fields) =>
      _api.list(
        comparison.url('diffstat', {
          'pagelen': '500',
          'fields': ['next', ...fields].join(','),
        }),
      );

  @override
  Future<List<Comment>> comments(PullRequestId id) async => _mapping.comments(
    await _api.list(
      _url(
        id,
        ['comments'],
        {
          'pagelen': '100',
          'fields': [
            'next',
            for (final field in BitbucketMapping.commentFields) 'values.$field',
          ].join(','),
        },
      ),
    ),
  );

  @override
  Future<Comment> addComment(
    PullRequestId id,
    String text, {
    CommentPlace? place,
    String? commit,
    String? replyTo,
  }) async {
    if (place != null && commit != null) {
      final now = await _api.object(
        _url(id, [], {'fields': 'source.commit.hash'}),
      );
      final latest = ((now['source'] as Json?)?['commit'] as Json?)?['hash'];
      if (latest is String && !_isSame(commit, latest)) throw newCommits;
    }
    return _sendComment('POST', _url(id, ['comments'], _oneComment), {
      ..._content(text),
      if (replyTo != null)
        'parent': {'id': int.parse(replyTo)}
      else if (place != null)
        'inline': BitbucketMapping.inlineFor(place),
    });
  }

  @override
  Future<Comment> editComment(
    PullRequestId id,
    String commentId,
    String text,
  ) => _sendComment(
    'PUT',
    _url(id, ['comments', commentId], _oneComment),
    _content(text),
  );

  static final Json _oneComment = {
    'fields': BitbucketMapping.commentFields.join(','),
  };

  Json _content(String text) => {
    'content': {'raw': _mapping.mentions.toCodes(text)},
  };

  Future<Comment> _sendComment(String method, Uri url, Json body) async {
    final answer = await _change(method, url, body);
    return _mapping.comment(jsonDecode(answer.body) as Json);
  }

  @override
  Future<void> deleteComment(PullRequestId id, String commentId) =>
      _change('DELETE', _url(id, ['comments', commentId]));

  @override
  Future<void> setResolved(
    PullRequestId id,
    String commentId, {
    required bool isResolved,
  }) async {
    try {
      await _change(
        isResolved ? 'POST' : 'DELETE',
        _url(id, ['comments', commentId, 'resolve']),
      );
    } on GitException catch (error) {
      if (error.failure != GitFailure.conflict &&
          error.failure != GitFailure.notFound) {
        rethrow;
      }
      // Bitbucket also answers like this when somebody else was faster.
      final now = await _api.object(
        _url(id, ['comments', commentId], _oneComment),
      );
      if (_mapping.comment(now).isResolved != isResolved) rethrow;
    }
  }

  @override
  Future<void> setApproved(PullRequestId id, {required bool isApproved}) =>
      _change(isApproved ? 'POST' : 'DELETE', _url(id, ['approve']));

  @override
  Future<void> decline(PullRequestId id) =>
      _change('POST', _url(id, ['decline']));

  @override
  Future<MergeResult> merge(PullRequestId id, MergeChoices choices) async {
    var answer = await _change('POST', _url(id, ['merge']), {
      'type': 'pullrequest',
      'message': ?choices.message,
      'close_source_branch': choices.deletesSourceBranch,
      'merge_strategy': BitbucketMapping.mergeStrategies.entries
          .firstWhere((each) => each.value == choices.strategy)
          .key,
    });
    // A slow merge gives an address to ask whether it is done. One in a queue
    // can take very long.
    final status = answer.location;
    if (status == null) return MergeResult.merged;
    for (var i = 0; i < 5; i++) {
      await Future<void>.delayed(mergeCheckDelay);
      answer = await _api.send('GET', status);
      final state = (jsonDecode(answer.body) as Json)['task_status'];
      if (state == 'SUCCESS') return MergeResult.merged;
    }
    return MergeResult.queued;
  }

  @override
  Future<void> editPullRequest(
    PullRequestId id, {
    required String title,
    required String description,
  }) => _update(id, {
    'title': title,
    'description': _mapping.mentions.toCodes(description),
  });

  @override
  Future<void> setDraft(PullRequestId id, {required bool isDraft}) =>
      _update(id, {'draft': isDraft});

  /// Changes some fields of an open pull request.
  Future<void> _update(PullRequestId id, Json changes) async {
    // Bitbucket would remove the reviewers that are not sent, and does not say
    // what happens to the other fields.
    const fields = [
      'title',
      'description',
      'reviewers.uuid',
      'close_source_branch',
      'draft',
    ];
    final now = await _api.object(_url(id, [], {'fields': fields.join(',')}));
    await _change('PUT', _url(id, []), {
      'title': now['title'],
      'description': now['description'] ?? '',
      'reviewers': now['reviewers'] ?? const <Json>[],
      'close_source_branch': now['close_source_branch'],
      'draft': now['draft'] ?? false,
      ...changes,
    });
  }

  /// Sends something that changes the list.
  Future<BitbucketAnswer> _change(String method, Uri url, [Json? body]) async {
    try {
      final answer = await _api.send(method, url, body: body);
      if (answer.status < 300) return answer;
      // A redirect, so nothing was changed.
      throw const GitException(
        GitFailure.refused,
        'Bitbucket did not do this. Try again later.',
      );
    } on TooLargeException {
      throw const GitException(
        GitFailure.refused,
        'Bitbucket took too long. Check whether it is done before you try '
        'again.',
      );
    } finally {
      // A list on its way can be from before this.
      _loadingOpen = null;
    }
  }

  static Uri _url(PullRequestId id, List<String> path, [Json? query]) =>
      BitbucketApi.url([
        'repositories',
        ...id.repository.split('/'),
        'pullrequests',
        '${id.number}',
        ...path,
      ], query);
}

/// What is known about the changed files of a pull request.
typedef _Files = ({
  Revision revision,
  _Comparison comparison,
  List<ChangedFile> files,

  /// By path.
  Map<String, String> diffs,

  /// Where the versions before the change are, by the path after it.
  Map<String, Uri> oldAddresses,
});

/// The commits that a pull request compares. [_address] is where Bitbucket has
/// their changed files:
/// `/2.0/repositories/acme-pay/billing-api/diffstat/<commits>?<options>`, with
/// `<source repository>:<commit>`, a carriage return and the other commit.
extension type _Comparison(Uri _address) {
  String get _source =>
      _address.pathSegments.skip(5).join('/').split('\r').first;
  String get sourceRepository => _source.split(':').first;
  String get sourceCommit => _source.split(':').last;

  /// Where a file of the source branch is.
  Uri sourceFile(String path) => BitbucketApi.url([
    'repositories',
    ...sourceRepository.split('/'),
    'src',
    sourceCommit,
    ...path.split('/'),
  ]);

  /// What the destination branch changed in a file since the branches parted.
  /// That is the same comparison from the other side.
  Uri destinationDiff(String path) {
    final [_, _, workspace, repository, ...] = _address.pathSegments;
    final destination = _address.path.split('%0D').last;
    return BitbucketApi.url(
      [
        'repositories',
        ...sourceRepository.split('/'),
        'diff',
        workspace,
        '$repository:$destination\r$sourceCommit',
      ],
      {'topic': 'true', 'path': path},
    );
  }

  /// [what] is `diffstat` or `diff`.
  Uri url(String what, [Json? query]) {
    final path = _address.pathSegments;
    return _address.replace(
      pathSegments: [...path.take(4), what, ...path.skip(5)],
      queryParameters: {..._address.queryParameters, ...?query},
    );
  }
}
