import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pr_eagle/core/models.dart';
import 'package:pr_eagle/git_providers/bitbucket/bitbucket_api.dart';
import 'package:pr_eagle/git_providers/bitbucket/bitbucket_mapping.dart';
import 'package:pr_eagle/git_providers/demo/demo_git_provider.dart';
import 'package:pr_eagle/git_providers/git_provider.dart';
import 'package:pr_eagle/git_providers/site_api.dart';

/// Answers like Bitbucket Cloud, with the pull requests of the demo. The shape
/// of its answers was taken from real ones.
class FakeBitbucket {
  FakeBitbucket([DemoGitProvider? demo]) : demo = demo ?? DemoGitProvider();

  static const email = 'milda@example.com';
  static const token = 'ATATT-secret';
  static const me = '{me}';

  /// Another user, who reviews some of the same pull requests.
  static const otherEmail = 'jonas@example.com';
  static const otherToken = 'ATATT-other';
  static const other = '{jonas}';

  static final _users = {
    for (final (email, token, id, name) in [
      (email, token, me, 'Milda E.'),
      (otherEmail, otherToken, other, 'Jonas L.'),
    ])
      'Basic ${base64Encode(utf8.encode('$email:$token'))}': (
        email: email,
        id: id,
        name: name,
      ),
  };

  final DemoGitProvider demo;

  /// Every request, such as `GET /user`.
  final requests = <String>[];

  /// The email of who sent each of the [requests].
  final senders = <String?>[];

  /// Holds back every answer until it completes.
  Completer<void>? gate;

  /// Answers instead of the usual ones.
  http.Response? Function(http.Request request)? instead;

  /// The workspaces and repositories that the user can see.
  Map<String, List<String>> repositories = {
    'acme-pay': [
      'billing-api',
      'billing-web',
      'design-system',
      'ledger-core',
      'reports',
      'website',
    ],
    'side-project': ['notes'],
  };

  /// The same for the user with [otherToken], if they see something else.
  Map<String, List<String>>? otherRepositories;

  late final client = MockClient((request) async {
    final path = request.url.path.replaceFirst('/2.0', '');
    final user = _users[request.headers['Authorization']];
    requests.add('${request.method} $path');
    senders.add(user?.email);
    await gate?.future;
    if (instead?.call(request) case final response?) return response;
    if (user == null) return _error(401, '');
    try {
      return await _answer(request);
    } on GitException catch (error) {
      final status = switch (error.failure) {
        GitFailure.notFound => 404,
        GitFailure.noPermission => 403,
        GitFailure.conflict => 409,
        _ => 400,
      };
      return _error(status, error.reason ?? error.message);
    }
  });

  late final api = BitbucketApi(client, email: email, token: token);

  Future<http.Response> _answer(http.Request request) async {
    final user = _users[request.headers['Authorization']]!;
    final repositories = user.id == other
        ? otherRepositories ?? this.repositories
        : this.repositories;
    final path = request.url.pathSegments.skip(1).toList();
    final query = request.url.queryParameters;
    switch (path) {
      case ['user']:
        return _json({'uuid': user.id, 'display_name': user.name});
      case ['user', 'workspaces']:
        return _page(request, [
          for (final slug in repositories.keys)
            {
              'workspace': {'slug': slug},
            },
        ]);
      case ['repositories', final workspace]:
        return _page(request, [
          for (final name
              in repositories[workspace] ??
                  (throw const GitException(GitFailure.notFound)))
            {'full_name': '$workspace/$name'},
        ]);
      case [
        'repositories',
        final workspace,
        final repository,
        'pullrequests',
        ...final rest,
      ]:
        final name = '$workspace/$repository';
        if (rest.isEmpty) {
          return _page(request, [
            for (final each in await demo.pullRequests(PullRequestTab.all))
              if (each.id.repository == name) _pullRequest(each),
          ]);
        }
        return _onPullRequest(request, (
          repository: name,
          number: int.parse(rest.first),
        ), rest.skip(1).toList());
      case ['repositories', _, _, 'file-conflicts', ...]:
        return _page(request, [
          for (final path in await demo.conflictingFiles(_revision(query).id))
            {
              'path': path,
              'scenario': 'content',
              'message': 'File modified in both source and destination',
            },
        ]);
      case ['repositories', _, _, 'diffstat', ...]:
        final revision = _revision(query);
        return _page(request, [
          for (final file in await demo.changedFiles(revision))
            _changedFile(file, revision.id),
        ]);
      // What the destination branch changed, compared from its side.
      case ['repositories', _, _, 'diff', final workspace, final commits]
          when commits.contains(':$_destinationCommit\r'):
        if (query['topic'] != 'true') break;
        final [repository, parted] = commits.split(':$_destinationCommit\r');
        for (final each in await demo.pullRequests(PullRequestTab.all)) {
          if (each.id.repository != '$workspace/$repository' ||
              each.commit != parted) {
            continue;
          }
          for (final file in await demo.changedFiles(each.revision)) {
            if ((file.oldPath ?? file.path) != query['path']) continue;
            return http.Response.bytes(
              utf8.encode(await demo.destinationDiff(each.revision, file)),
              200,
            );
          }
        }
      case ['repositories', _, _, 'diff', ...]:
        final revision = _revision(query);
        final paths = request.url.queryParametersAll['path'];
        return http.Response.bytes(
          utf8.encode(
            [
              for (final file in await demo.changedFiles(revision))
                if (paths == null || paths.contains(file.path))
                  _diff(file, await demo.fileDiff(revision, file)),
            ].join(),
          ),
          200,
        );
      case ['repositories', final a, final b, 'src', final commit, ...final p]:
        final path = p.join('/');
        final isOld = commit.startsWith(_oldCommit);
        final side = isOld ? FileSide.old : FileSide.now;
        for (final each in await demo.pullRequests(PullRequestTab.all)) {
          final wanted = isOld ? '$_oldCommit${each.id.number}' : each.commit;
          if (each.id.repository != '$a/$b' || wanted != commit) continue;
          for (final file in await demo.changedFiles(each.revision)) {
            final now = isOld ? file.oldPath ?? file.path : file.path;
            if (now != path) continue;
            if (query['format'] == 'meta') {
              return _json({
                'size': await demo.fileSize(each.revision, file, side),
              });
            }
            return http.Response.bytes(
              await demo.fileBytes(each.revision, file, side),
              200,
            );
          }
          return http.Response.bytes(
            await demo.repositoryFile(each.revision, path, side),
            200,
          );
        }
    }
    throw const GitException(GitFailure.notFound);
  }

  Future<http.Response> _onPullRequest(
    http.Request request,
    PullRequestId id,
    List<String> path,
  ) async {
    final now = await demo.pullRequest(id);
    _numbers[id.number] = id;
    Json body() => jsonDecode(request.body) as Json;
    switch ((request.method, path)) {
      case ('GET', []):
        return _json(_pullRequest(now));
      case ('PUT', []):
        final {
          'title': String title,
          'description': String description,
          'reviewers': List<dynamic> reviewers,
          'draft': bool isDraft,
          'close_source_branch': bool deletesBranch,
        } = body();
        if (reviewers.length != now.reviewers.where((r) => r.isAsked).length) {
          return _error(400, 'This would remove reviewers');
        }
        if (deletesBranch != now.deletesSourceBranch) {
          return _error(400, 'This would change what happens to the branch');
        }
        await demo.editPullRequest(id, title: title, description: description);
        await demo.setDraft(id, isDraft: isDraft);
        return _json({});
      case ('GET', ['mergeability', 'checks']):
        final (:approvalsNeeded, :hasConflicts, :isBlocked) = await demo
            .mergeChecks(id);
        return _page(request, [
          {
            'type': 'pullrequest_state_check',
            'status': isBlocked ? 'FAILED' : 'PASSED',
            'blocking': isBlocked,
          },
          {
            'type': 'git_mergeability_check',
            'status': hasConflicts! ? 'FAILED' : 'PASSED',
            'reason': hasConflicts ? 'conflicts' : 'clean',
          },
          if (approvalsNeeded case final needed?)
            {
              'type': 'standard_merge_check',
              'check': {'kind': 'minimum_approvals'},
              'requirement': {'minimum_approvals': needed},
              'observed': {'approval_count': now.approvals},
            },
        ]);
      case ('GET', [('diffstat' || 'conflicts') && final what]):
        final commits = '${id.repository}:${now.commit}\r$_destinationCommit';
        return http.Response(
          '',
          302,
          headers: {
            'location':
                'https://api.bitbucket.org/2.0/repositories/${id.repository}'
                '/${what == 'conflicts' ? 'file-conflicts' : what}'
                '/${commits.replaceAll('\r', '%0D')}'
                '?from_pullrequest_id=${id.number}&topic=true',
          },
        );
      case ('GET', ['statuses']):
        return _page(request, [
          for (final (index, build) in (await demo.builds(id)).indexed)
            {
              'key': 'build-$index',
              'name': build.name,
              'state': switch (build.state) {
                BuildState.passed => 'SUCCESSFUL',
                BuildState.failed => 'FAILED',
                BuildState.running => 'INPROGRESS',
                BuildState.stopped => 'STOPPED',
              },
            },
        ]);
      case ('GET', ['comments']):
        return _page(request, [
          for (final comment in await demo.comments(id)) _comment(comment),
        ]);
      case ('POST', ['comments']):
        final json = body();
        final added = await demo.addComment(
          id,
          (json['content'] as Json)['raw'] as String,
          replyTo: switch (json['parent']) {
            {'id': final int id} => _idOf(id),
            _ => null,
          },
          place: switch (json['inline']) {
            final Json inline => _place(inline),
            _ => null,
          },
        );
        return _json(_comment(added), 201);
      case ('PUT', ['comments', final comment]):
        final text = (body()['content'] as Json)['raw'] as String;
        return _json(
          _comment(await demo.editComment(id, _idOf(int.parse(comment)), text)),
        );
      case ('DELETE', ['comments', final comment]):
        await demo.deleteComment(id, _idOf(int.parse(comment)));
        return http.Response('', 204);
      case ('POST' || 'DELETE', ['comments', final comment, 'resolve']):
        final isResolved = request.method == 'POST';
        final thread = _idOf(int.parse(comment));
        final now = (await demo.comments(id)).firstWhere((c) => c.id == thread);
        if (now.isResolved == isResolved) {
          return _json(<String, Object>{}, isResolved ? 409 : 404);
        }
        await demo.setResolved(id, thread, isResolved: isResolved);
        return isResolved
            ? _json({'type': 'comment_resolution'})
            : http.Response('', 204);
      case ('GET', ['comments', final comment]):
        return _json(
          _comment(
            (await demo.comments(
              id,
            )).firstWhere((c) => c.id == _idOf(int.parse(comment))),
          ),
        );
      case ('POST' || 'DELETE', ['approve']):
        await demo.setApproved(id, isApproved: request.method == 'POST');
        return request.method == 'POST'
            ? _json({'approved': true})
            : http.Response('', 204);
      case ('POST', ['decline']):
        await demo.decline(id);
        return _json({'state': 'DECLINED'});
      case ('POST', ['merge']):
        final {
          'merge_strategy': String strategy,
          'close_source_branch': bool deletesSourceBranch,
        } = body();
        final result = await demo.merge(id, (
          strategy: BitbucketMapping.mergeStrategies[strategy]!,
          message: body()['message'] as String?,
          deletesSourceBranch: deletesSourceBranch,
        ));
        if (result == MergeResult.merged) return _json({'state': 'MERGED'});
        return http.Response(
          '',
          202,
          headers: {'location': '${request.url}/task-status/7'},
        );
      case ('GET', ['merge', 'task-status', '7']):
        return _json({
          'task_status': now.state == PullRequestState.merged
              ? 'SUCCESS'
              : 'PENDING',
        });
    }
    throw const GitException(GitFailure.notFound);
  }

  Revision _revision(Map<String, String> query) =>
      (id: _numbers[int.parse(query['from_pullrequest_id']!)]!, commit: '');

  /// The pull requests that were asked for. Numbers of the demo are unique.
  final _numbers = <int, PullRequestId>{};
  final _commentIds = <String>[];

  int _numberOf(String comment) {
    if (!_commentIds.contains(comment)) _commentIds.add(comment);
    return _commentIds.indexOf(comment) + 1;
  }

  String _idOf(int comment) => _commentIds[comment - 1];

  static Json _person(Person person) => {
    'type': 'user',
    'uuid': '{${person.id}}',
    'display_name': person.name,
  };

  Json _pullRequest(PullRequest it) {
    Json participant(Reviewer each) => {
      'user': _person(each.person),
      'role': each.isAsked ? 'REVIEWER' : 'PARTICIPANT',
      'approved': each.state == ReviewState.approved,
      'state': switch (each.state) {
        ReviewState.approved => 'approved',
        ReviewState.changesRequested => 'changes_requested',
        ReviewState.notReviewed => null,
      },
    };
    final strategies = [
      for (final each in it.mergeStrategies)
        BitbucketMapping.mergeStrategies.entries
            .firstWhere((entry) => entry.value == each)
            .key,
    ];
    return {
      'id': it.id.number,
      'title': it.title,
      'description': it.description,
      'rendered': {
        'description': {'html': ''},
      },
      'state': it.state.name.toUpperCase(),
      'draft': it.isDraft,
      'created_on': it.createdOn.toUtc().toIso8601String(),
      'comment_count': it.commentCount,
      'close_source_branch': it.deletesSourceBranch,
      'author': _person(it.author),
      'source': {
        'branch': {'name': it.sourceBranch},
        'commit': {'hash': it.commit},
      },
      'destination': {
        'branch': {
          'name': it.destinationBranch,
          'merge_strategies': strategies.reversed.toList(),
          'default_merge_strategy': strategies.first,
        },
      },
      'reviewers': [
        for (final each in it.reviewers)
          if (each.isAsked) _person(each.person),
      ],
      'participants': [
        for (final each in it.reviewers) participant(each),
        // The author takes part without having reviewed.
        if (it.reviewers.every((each) => each.person.id != it.author.id))
          participant(Reviewer(it.author, ReviewState.notReviewed, false)),
      ],
    };
  }

  static const _destinationCommit = 'd35717a71074';

  /// Where the branches parted, followed by the number of the pull request.
  static const _oldCommit = 'ba5e';

  static Json _changedFile(ChangedFile file, PullRequestId id) {
    Json version(String path) => {
      'path': path,
      'links': {
        'self': {
          'href': BitbucketApi.url([
            'repositories',
            ...id.repository.split('/'),
            'src',
            '$_oldCommit${id.number}',
            ...path.split('/'),
          ]).toString(),
        },
      },
      'attributes': [if (file.isBinary) 'binary'],
    };
    return {
      'status': file.change == FileChange.deleted
          ? 'removed'
          : file.change.name,
      'lines_added': file.lines.added,
      'lines_removed': file.lines.removed,
      'old': file.change == FileChange.added
          ? null
          : version(file.oldPath ?? file.path),
      'new': file.change == FileChange.deleted ? null : version(file.path),
    };
  }

  /// Adds what Git writes above the lines of a file.
  static String _diff(ChangedFile file, String diff) {
    String quoted(String name) => name.codeUnits.every((unit) => unit < 128)
        ? name
        : '"${[for (final byte in utf8.encode(name))
            if (byte < 128) String.fromCharCode(byte) else '\\${byte.toRadixString(8)}'].join()}"';
    final path = file.path;
    final [_, ...rest] = diff.split('\n');
    return [
      'diff --git ${quoted('a/${file.oldPath ?? path}')} ${quoted('b/$path')}',
      if (file.oldPath case final old?) ...[
        'rename from ${quoted(old)}',
        'rename to ${quoted(path)}',
      ],
      'index 1234567..89abcde 100644',
      for (final line in rest)
        if (line.startsWith('--- a/') || line.startsWith('+++ b/'))
          line.substring(0, 4) + quoted(line.substring(4))
        else
          line,
    ].join('\n');
  }

  Json _comment(Comment it) => {
    'id': _numberOf(it.id),
    'deleted': it.isDeleted,
    'pending': false,
    'created_on': it.createdOn.toUtc().toIso8601String(),
    'content': {'raw': it.text, 'html': ''},
    'user': _person(it.author),
    if (it.replyTo case final parent?) 'parent': {'id': _numberOf(parent)},
    if (it.isResolved) 'resolution': {'type': 'comment_resolution'},
    if (it.place case final place?)
      'inline': {
        'path': place.path,
        for (final name in ['from', 'to', 'start_from', 'start_to']) name: null,
        ...BitbucketMapping.inlineFor(place),
        'outdated': it.isOutdated,
      },
  };

  static CommentPlace _place(Json inline) {
    final last = inline['to'] ?? inline['from'];
    final first = inline['start_to'] ?? inline['start_from'] ?? last;
    return (
      path: inline['path'] as String,
      lines: last == null
          ? null
          : (
              side: inline['to'] == null ? FileSide.old : FileSide.now,
              first: first as int,
              last: last as int,
            ),
    );
  }

  /// Every page is short, so that most lists have several.
  static http.Response _page(http.Request request, List<Json> values) {
    const size = 30;
    final query = request.url.queryParameters;
    final page = int.parse(query['page'] ?? '1');
    final next = request.url.replace(
      queryParameters: {...query, 'page': '${page + 1}'},
    );
    return _json({
      'values': values.skip((page - 1) * size).take(size).toList(),
      if (values.length > page * size) 'next': '$next',
    });
  }

  static http.Response _json(Json json, [int status = 200]) =>
      http.Response.bytes(utf8.encode(jsonEncode(json)), status);

  static http.Response _error(int status, String message) => _json({
    'type': 'error',
    'error': {'message': message},
  }, status);
}
