import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pr_eagle/core/models.dart';
import 'package:pr_eagle/git_providers/demo/demo_git_provider.dart';
import 'package:pr_eagle/git_providers/git_provider.dart';
import 'package:pr_eagle/git_providers/github/github_api.dart';
import 'package:pr_eagle/git_providers/site_api.dart';

import 'graphql.dart';

/// Answers like GitHub, with the pull requests of the demo. The shape of the
/// REST answers was taken from real ones, and that of the GraphQL ones from
/// GitHub's schema.
class FakeGitHub {
  FakeGitHub([DemoGitProvider? demo]) : demo = demo ?? DemoGitProvider();

  static const token = 'ghp_secret';
  static const login = 'milda';
  static const me = 'github:1';

  final DemoGitProvider demo;

  /// Every request, such as `GET /user` or `Comments` for a GraphQL query.
  final requests = <String>[];

  /// What was sent with the last GraphQL query of each name.
  final sent = <String, Json>{};

  /// Answers instead of the usual ones. Gets the name of a GraphQL query too.
  http.Response? Function(http.Request request, String name)? instead;

  /// What the user wrote when they approved.
  String? reviewText;

  /// Whether the user has a review that is not submitted yet.
  bool hasStartedReview = false;

  List<String> repositories = [
    'acme-pay/reports',
    'acme-pay/billing-api',
    'acme-pay/billing-web',
    'acme-pay/design-system',
    'acme-pay/ledger-core',
    'acme-pay/website',
    'milda/notes',
  ];

  late final client = MockClient((request) async {
    final isGraphQl = request.url.path == '/graphql';
    final document = isGraphQl
        ? GraphQlDocument.parse(_body(request)['query'] as String)
        : null;
    final name = document?.name ?? '${request.method} ${request.url.path}';
    requests.add(name);
    if (document != null) {
      sent[name] = _body(request)['variables'] as Json;
    } else if (request.body.isNotEmpty) {
      sent[name] = _body(request);
    }
    if (instead?.call(request, name) case final response?) return response;
    if (request.headers['Authorization'] != 'Bearer $token') {
      return _json({'message': 'Bad credentials'}, 401);
    }
    try {
      if (document == null) return await _rest(request);
      return _json({'data': document.select(await _graphQl(document.name))});
    } on GitException catch (error) {
      final message = error.reason ?? error.message;
      if (isGraphQl) {
        return _json({
          'data': {'repository': null},
          'errors': [
            {
              'type': switch (error.failure) {
                GitFailure.notFound => 'NOT_FOUND',
                GitFailure.noPermission => 'FORBIDDEN',
                _ => 'UNPROCESSABLE',
              },
              'message': message,
            },
          ],
        });
      }
      return switch (error.failure) {
        GitFailure.notFound => _json({'message': 'Not Found'}, 404),
        GitFailure.noPermission => _json({'message': message}, 403),
        _ => _json({
          'message': 'Validation Failed',
          'errors': [
            {'code': 'custom', 'message': message},
          ],
        }, 422),
      };
    }
  });

  late final api = GitHubApi(client, token: token);

  static Json _body(http.Request request) => jsonDecode(request.body) as Json;

  Future<Json> _graphQl(String name) async {
    final variables = sent[name]!;
    final after = int.parse(variables['after'] as String? ?? '0');
    Json page(List<Object> nodes, {int size = 7}) =>
        _connection(nodes, after, size);
    if (variables case {'thread': final String thread}) {
      final (:id, comment: first) = _commentOf(int.parse(thread.substring(1)));
      switch (name) {
        case 'Reply':
          final added = await demo.addComment(
            id,
            variables['body'] as String,
            replyTo: first,
          );
          return {
            'addPullRequestReviewThreadReply': {'comment': _comment(id, added)},
          };
        case 'Resolve' || 'Unresolve':
          await demo.setResolved(id, first, isResolved: name == 'Resolve');
          return {
            '${name.toLowerCase()}ReviewThread': {'clientMutationId': null},
          };
        case 'ThreadComments':
          final all = await demo.comments(id);
          return {
            'node': {
              '__typename': 'PullRequestReviewThread',
              'comments': page([
                for (final each in all)
                  if (!each.isDeleted && (each.replyTo ?? each.id) == first)
                    _comment(id, each),
              ], size: 2),
            },
          };
      }
    }
    if (variables case {'id': final String node}) {
      final id = _pullRequests[node]!;
      switch (name) {
        case 'ToDraft' || 'ToReady':
          await demo.setDraft(id, isDraft: name == 'ToDraft');
          return {
            name == 'ToDraft'
                ? 'convertPullRequestToDraft'
                : 'markPullRequestReadyForReview': {
              'clientMutationId': null,
            },
          };
        case 'Enqueue':
          await demo.merge(id, (
            strategy: MergeStrategy.mergeCommit,
            message: null,
            deletesSourceBranch: false,
          ));
          return {
            'enqueuePullRequest': {'clientMutationId': null},
          };
      }
    }
    switch (name) {
      case 'AskedForReview':
        return {'search': page([])};
      case 'DeleteBranch':
        return {
          'deleteRef': {'clientMutationId': null},
        };
    }
    final repository = '${variables['owner']}/${variables['name']}';
    if (!repositories.contains(repository)) {
      throw const GitException(GitFailure.notFound);
    }
    switch (name) {
      case 'OpenPullRequests':
        return {
          'repository': {
            'pullRequests': page([
              for (final each in await demo.pullRequests(PullRequestTab.all))
                if (each.id.repository == repository) _pullRequest(each),
            ], size: 2),
          },
        };
      case 'FileSize':
        final [commit, path] = (variables['file'] as String).split(':');
        final bytes = await _content(repository, commit, path);
        return {
          'repository': {
            'object': {'__typename': 'Blob', 'byteSize': bytes.length},
          },
        };
    }
    final id = (repository: repository, number: variables['number'] as int);
    final now = await demo.pullRequest(id);
    return {
      'repository': {
        'pullRequest': {
          ..._pullRequest(now),
          ...await switch (name) {
            'PullRequest' => Future.value(<String, dynamic>{}),
            'LineCounts' => _lineCounts(id),
            'Builds' => _builds(id, page),
            'MergeChecks' => _mergeChecks(now),
            'Current' => Future.value(<String, dynamic>{
              'isMergeQueueEnabled': demo.hasMergeQueue,
              'headRef': {'id': 'branch'},
            }),
            'BeforeComment' => Future.value(<String, dynamic>{
              'reviews': {'totalCount': hasStartedReview ? 1 : 0},
            }),
            'Comments' => _general(id, page),
            'Reviews' => Future.value(<String, dynamic>{
              'reviews': page([
                if (reviewText case final text?)
                  _comment(
                    id,
                    Comment(
                      id: 'review',
                      author: const Person(id: 'me', name: 'Milda E.'),
                      createdOn: now.createdOn,
                      text: text,
                    ),
                  ),
              ]),
            }),
            'Threads' => _threads(id, page),
            _ => throw StateError('Unknown query $name'),
          },
        },
      },
    };
  }

  static Json _connection(List<Object> nodes, int after, int size) => {
    'nodes': nodes.skip(after).take(size).toList(),
    'pageInfo': {
      'hasNextPage': nodes.length > after + size,
      'endCursor': '${after + size}',
    },
  };

  Future<Json> _lineCounts(PullRequestId id) async {
    final lines = await demo.lineCounts(id);
    return {'additions': lines.added, 'deletions': lines.removed};
  }

  Future<Json> _builds(
    PullRequestId id,
    Json Function(List<Object> nodes) page,
  ) async {
    final builds = await demo.builds(id);
    return {
      'statusCheckRollup': builds.isEmpty
          ? null
          : {
              'contexts': page([
                for (final build in builds)
                  {
                    '__typename': 'CheckRun',
                    'name': build.name,
                    'status': build.state == BuildState.running
                        ? 'IN_PROGRESS'
                        : 'COMPLETED',
                    'conclusion': switch (build.state) {
                      BuildState.running => null,
                      BuildState.passed => 'SUCCESS',
                      BuildState.failed => 'FAILURE',
                      BuildState.stopped => 'CANCELLED',
                    },
                  },
              ]),
            },
    };
  }

  Future<Json> _mergeChecks(PullRequest now) async {
    final (:approvalsNeeded, :hasConflicts, isBlocked: _) = await demo
        .mergeChecks(now.id);
    final isMissing = now.approvals < (approvalsNeeded ?? 0);
    return {
      'mergeable': hasConflicts! ? 'CONFLICTING' : 'MERGEABLE',
      'mergeStateStatus': hasConflicts
          ? 'DIRTY'
          : now.isDraft
          ? 'DRAFT'
          : isMissing
          ? 'BLOCKED'
          : 'CLEAN',
      'reviewDecision': isMissing ? 'REVIEW_REQUIRED' : null,
      'baseRef': {
        'refUpdateRule': {'requiredApprovingReviewCount': approvalsNeeded},
        'rules': {'nodes': <Json>[]},
      },
    };
  }

  /// GitHub has no answers to comments on a pull request, so these count as
  /// further comments.
  Future<Json> _general(
    PullRequestId id,
    Json Function(List<Object> nodes) page,
  ) async => {
    'comments': page([
      for (final each in await demo.comments(id))
        if (each.place == null && !each.isDeleted) _comment(id, each),
    ]),
  };

  Future<Json> _threads(
    PullRequestId id,
    Json Function(List<Object> nodes) page,
  ) async {
    final all = await demo.comments(id);
    return {
      'reviewThreads': page([
        for (final first in all)
          if (first.place case final place? when first.replyTo == null)
            {
              'id': 'T${_numberOf(id, first.id)}',
              'isResolved': first.isResolved,
              'isOutdated': first.isOutdated,
              'path': place.path,
              'subjectType': place.lines == null ? 'FILE' : 'LINE',
              'diffSide': place.lines?.side == FileSide.old ? 'LEFT' : 'RIGHT',
              'startDiffSide': place.lines?.side == FileSide.old
                  ? 'LEFT'
                  : 'RIGHT',
              for (final (name, line) in [
                ('line', place.lines?.last),
                ('startLine', place.lines?.first),
              ]) ...{
                name: first.isOutdated ? null : line,
                'original${name[0].toUpperCase()}${name.substring(1)}': line,
              },
              'comments': _connection(
                [
                  for (final each in all)
                    if (!each.isDeleted &&
                        (each.replyTo ?? each.id) == first.id)
                      _comment(id, each),
                ],
                0,
                2,
              ),
            },
      ]),
    };
  }

  /// The commit where the branches parted, followed by the number of the pull
  /// request.
  static const _parted = 'ba5e';

  /// The commit of the destination branch, followed by the same.
  static const _base = 'd357';

  Future<http.Response> _rest(http.Request request) async {
    final path = request.url.pathSegments;
    final query = request.url.queryParameters;
    Json body() => _body(request);
    switch ((request.method, path)) {
      case ('GET', ['user']):
        return _json({'login': login, 'id': 1, 'name': 'Milda E.'});
      case ('GET', ['user', 'repos']):
        return _page(request, [
          for (final each in repositories) {'full_name': each},
        ], size: 3);
      case (
        'PATCH' || 'DELETE',
        ['repos', _, _, 'issues' || 'pulls', 'comments', final number],
      ):
        final (:id, :comment) = _commentOf(int.parse(number));
        if (request.method == 'DELETE') {
          await demo.deleteComment(id, comment);
          return http.Response('', 204);
        }
        final changed = await demo.editComment(
          id,
          comment,
          body()['body'] as String,
        );
        return _json({'body': changed.text});
      case ('GET', ['repos', final a, final b, 'contents', ...final file]):
        return http.Response.bytes(
          await _content('$a/$b', query['ref']!, file.join('/')),
          200,
        );
      case ('GET', ['repos', final a, final b, 'compare', final commits]):
        final [from, to] = commits.split('...');
        if (request.headers['Accept'] == GitHubApi.asDiff) {
          return _diff((await _at('$a/$b', to)).pullRequest);
        }
        if (from.startsWith(_base)) {
          return _json({
            'merge_base_commit': {'sha': from.replaceFirst(_base, _parted)},
          });
        }
        final (:pullRequest, isOld: _) = await _at('$a/$b', from);
        if (to != pullRequest.destinationBranch) break;
        return _json({'files': await _destinationFiles(pullRequest)});
      case (
        _,
        [
          'repos',
          final a,
          final b,
          'pulls' || 'issues',
          final number,
          ...final rest,
        ],
      ):
        return _onPullRequest(request, (
          repository: '$a/$b',
          number: int.parse(number),
        ), rest);
    }
    throw const GitException(GitFailure.notFound);
  }

  Future<http.Response> _onPullRequest(
    http.Request request,
    PullRequestId id,
    List<String> path,
  ) async {
    final now = await demo.pullRequest(id);
    Json body() => _body(request);
    switch ((request.method, path)) {
      case ('GET', []):
        return _json({
          'changed_files': (await demo.changedFiles(now.revision)).length,
          'head': {'sha': now.commit},
          'base': {'sha': '$_base${id.number}', 'ref': now.destinationBranch},
        });
      case ('PATCH', []):
        final changes = body();
        if (changes['state'] == 'closed') {
          await demo.decline(id);
        } else {
          await demo.editPullRequest(
            id,
            title: changes['title'] as String,
            description: changes['body'] as String,
          );
        }
        return _json({'number': id.number});
      case ('GET', ['files']):
        return _page(request, [
          for (final file in await demo.changedFiles(now.revision))
            await _changedFile(now, file),
        ]);
      case ('POST', ['comments']):
        final json = body();
        final isOnPullRequest = request.url.path.contains('/issues/');
        if (!isOnPullRequest && json['commit_id'] != now.commit) break;
        final last = json['line'] as int?;
        final added = await demo.addComment(
          id,
          json['body'] as String,
          place: isOnPullRequest
              ? null
              : (
                  path: json['path'] as String,
                  lines: last == null
                      ? null
                      : (
                          side: json['side'] == 'LEFT'
                              ? FileSide.old
                              : FileSide.now,
                          first: json['start_line'] as int? ?? last,
                          last: last,
                        ),
                ),
        );
        return _json({
          'id': _numberOf(id, added.id),
          'created_at': _time(added.createdOn),
        }, 201);
      case ('POST', ['reviews']) when body()['event'] == 'APPROVE':
        await demo.setApproved(id, isApproved: true);
        return _json({'state': 'APPROVED'});
      case ('PUT', ['reviews', '1', 'dismissals']):
        await demo.setApproved(id, isApproved: false);
        return _json({'state': 'DISMISSED'});
      case ('PUT', ['merge']):
        final json = body();
        try {
          await demo.merge(id, (
            strategy: switch (json['merge_method']) {
              'squash' => MergeStrategy.squash,
              'rebase' => MergeStrategy.rebaseFastForward,
              _ => MergeStrategy.mergeCommit,
            },
            message: json['commit_title'] as String?,
            deletesSourceBranch: false,
          ));
        } on GitException catch (error) {
          return _json({'message': error.message}, 405);
        }
        return _json({'merged': true});
    }
    throw const GitException(GitFailure.notFound);
  }

  Future<http.Response> _diff(PullRequest now) async => http.Response.bytes(
    utf8.encode(
      [
        for (final file in await demo.changedFiles(now.revision))
          'diff --git a/${file.oldPath ?? file.path} b/${file.path}\n'
              '${await demo.fileDiff(now.revision, file)}',
      ].join(),
    ),
    200,
  );

  /// The pull request that has a commit, and whether that is the one where the
  /// branches parted.
  Future<({PullRequest pullRequest, bool isOld})> _at(
    String repository,
    String commit,
  ) async {
    for (final each in await demo.pullRequests(PullRequestTab.all)) {
      if (each.id.repository != repository) continue;
      final isOld = commit == '$_parted${each.id.number}';
      if (isOld || commit == each.commit) {
        return (pullRequest: each, isOld: isOld);
      }
    }
    throw const GitException(GitFailure.notFound);
  }

  Future<List<int>> _content(
    String repository,
    String commit,
    String path,
  ) async {
    final (:pullRequest, :isOld) = await _at(repository, commit);
    final side = isOld ? FileSide.old : FileSide.now;
    return demo.repositoryFile(pullRequest.revision, path, side);
  }

  Future<Json> _changedFile(PullRequest now, ChangedFile file) async {
    final diff = await demo.fileDiff(now.revision, file);
    final side = file.hasVersion(FileSide.now) ? FileSide.now : FileSide.old;
    return {
      'sha':
          '${Object.hashAll(await demo.fileBytes(now.revision, file, side))}',
      'filename': file.path,
      'previous_filename': ?file.oldPath,
      'status': file.change == FileChange.deleted
          ? 'removed'
          : file.change.name,
      'additions': file.lines.added,
      'deletions': file.lines.removed,
      'changes': file.lines.added + file.lines.removed,
      'contents_url':
          'https://api.github.com/repos/${now.id.repository}/contents/'
          '${Uri.encodeComponent(file.path)}?ref='
          // Where a deleted file still was.
          '${side == FileSide.now ? now.commit : '$_base${now.id.number}'}',
      'patch': ?_patchIn(diff),
    };
  }

  /// GitHub leaves out what Git writes above the lines.
  static String? _patchIn(String diff) {
    final start = diff.indexOf('@@ ');
    if (start < 0) return null;
    // An empty unchanged line at the end is still a space.
    final end = diff.endsWith('\n') ? diff.length - 1 : diff.length;
    return diff.substring(start, end);
  }

  Future<List<Json>> _destinationFiles(PullRequest now) async {
    final changed = <Json>[];
    for (final file in await demo.changedFiles(now.revision)) {
      final diff = await demo.destinationDiff(now.revision, file);
      if (diff.isEmpty) continue;
      final path = file.oldPath ?? file.path;
      changed.add({
        'sha': 'theirs $path',
        'filename': path,
        'status': diff.contains('+++ /dev/null') ? 'removed' : 'modified',
        'additions': 1,
        'deletions': 1,
        'changes': 2,
        'patch': ?_patchIn(diff),
      });
    }
    return changed;
  }

  final _commentIds = <({PullRequestId id, String comment})>[];

  int _numberOf(PullRequestId id, String comment) {
    final known = (id: id, comment: comment);
    if (!_commentIds.contains(known)) _commentIds.add(known);
    return _commentIds.indexOf(known) + 1;
  }

  ({PullRequestId id, String comment}) _commentOf(int number) =>
      number <= _commentIds.length
      ? _commentIds[number - 1]
      : throw const GitException(GitFailure.notFound);

  Json _comment(PullRequestId id, Comment it) => {
    '__typename': 'Comment',
    'fullDatabaseId': '${_numberOf(id, it.id)}',
    'state': 'SUBMITTED',
    for (final name in ['createdAt', 'publishedAt', 'submittedAt'])
      name: _time(it.createdOn),
    'body': it.text,
    'author': _person(it.author),
  };

  /// GitHub gives whole seconds.
  static String _time(DateTime time) =>
      '${time.toUtc().toIso8601String().split('.').first}Z';

  /// Numbers for people, starting with the user.
  final _people = <String>['me'];

  Json _person(Person person) {
    if (!_people.contains(person.id)) _people.add(person.id);
    return {
      '__typename': 'User',
      'login': person.id == 'me' ? login : person.id,
      'databaseId': _people.indexOf(person.id) + 1,
      'name': person.name,
    };
  }

  final _pullRequests = <String, PullRequestId>{};

  Json _pullRequest(PullRequest it) {
    final node = 'PR${it.id.number}';
    _pullRequests[node] = it.id;
    Json asked(Reviewer each) => {
      '__typename': 'ReviewRequestedEvent',
      'requestedReviewer': _person(each.person),
    };
    return {
      '__typename': 'PullRequest',
      'id': node,
      'number': it.id.number,
      'title': it.title,
      'body': it.description,
      'state': it.state == PullRequestState.declined
          ? 'CLOSED'
          : it.state.name.toUpperCase(),
      'isDraft': it.isDraft,
      'createdAt': _time(it.createdOn),
      'headRefName': it.sourceBranch,
      'headRefOid': it.commit,
      'baseRefName': it.destinationBranch,
      'isCrossRepository': false,
      'headRepositoryOwner': {'login': 'acme-pay'},
      'totalCommentsCount': it.commentCount,
      'author': _person(it.author),
      'repository': {
        for (final (name, strategy) in [
          ('mergeCommitAllowed', MergeStrategy.mergeCommit),
          ('squashMergeAllowed', MergeStrategy.squash),
          ('rebaseMergeAllowed', MergeStrategy.rebaseFastForward),
        ])
          name: it.mergeStrategies.contains(strategy),
        'viewerDefaultMergeMethod': 'SQUASH',
        'deleteBranchOnMerge': it.deletesSourceBranch,
      },
      'reviewRequests': {
        'nodes': [
          for (final each in it.reviewers)
            if (each.isAsked && each.state == ReviewState.notReviewed)
              asked(each),
        ],
      },
      'latestOpinionatedReviews': {
        'nodes': [
          for (final each in it.reviewers)
            if (each.state != ReviewState.notReviewed)
              {
                'fullDatabaseId': '1',
                'state': each.state == ReviewState.approved
                    ? 'APPROVED'
                    : 'CHANGES_REQUESTED',
                'author': _person(each.person),
              },
        ],
      },
      'latestReviews': {'nodes': <Json>[]},
      'timelineItems': {
        'nodes': [
          for (final each in it.reviewers)
            if (each.isAsked) asked(each),
        ],
      },
    };
  }

  /// Tells in a header where the other pages are.
  static http.Response _page(
    http.Request request,
    List<Json> values, {
    int size = 30,
  }) {
    final query = request.url.queryParameters;
    final page = int.parse(query['page'] ?? '1');
    final last = (values.length / size).ceil();
    String link(int page) =>
        '<${request.url.replace(queryParameters: {...query, 'page': '$page'})}>';
    return http.Response.bytes(
      utf8.encode(
        jsonEncode(values.skip((page - 1) * size).take(size).toList()),
      ),
      200,
      headers: {
        if (page < last)
          'link': '${link(page + 1)}; rel="next", ${link(last)}; rel="last"',
      },
    );
  }

  static http.Response _json(Json json, [int status = 200]) =>
      http.Response.bytes(utf8.encode(jsonEncode(json)), status);
}
