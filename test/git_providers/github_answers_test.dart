import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:pr_eagle/core/diff.dart';
import 'package:pr_eagle/core/models.dart';
import 'package:pr_eagle/git_providers/git_provider.dart';
import 'package:pr_eagle/git_providers/github/github_api.dart';
import 'package:pr_eagle/git_providers/github/github_connection.dart';
import 'package:pr_eagle/git_providers/github/github_git_provider.dart';
import 'package:pr_eagle/git_providers/github/github_mapping.dart';
import 'package:pr_eagle/git_providers/site_api.dart';

import '../support/fake_github.dart';
import 'git_provider_tests.dart';

/// The latest commit in made-up answers.
const _head = 'head1';

/// What only GitHub does. The rest is in the tests for every provider.
void main() {
  const id = (repository: 'acme-pay/billing-api', number: 482);
  late FakeGitHub site;
  late GitHubGitProvider provider;

  setUp(() {
    site = FakeGitHub();
    provider = GitHubGitProvider(
      site.api,
      me: FakeGitHub.me,
      repositories: ['acme-pay/billing-api', 'acme-pay/reports'],
      mergeCheckDelay: Duration.zero,
    );
  });

  http.Response json(Object body, [int status = 200]) =>
      http.Response.bytes(utf8.encode(jsonEncode(body)), status);

  /// Answers queries with parts of a pull request.
  void answer(Map<String, Json> queries) =>
      site.instead = (_, name) => switch (queries[name]) {
        null => null,
        final found => json({
          'data': {
            'repository': {'pullRequest': found},
          },
        }),
      };

  Json page(List<Json> nodes) => {
    'nodes': nodes,
    'pageInfo': {'hasNextPage': false, 'endCursor': null},
  };

  Json user(int number, String login, [String? name]) => {
    '__typename': 'User',
    'databaseId': number,
    'login': login,
    'name': name,
  };

  final me = user(1, 'milda', 'Milda E.'), jonas = user(2, 'jonas');

  /// A pull request as the query of the list gives it.
  Json pullRequest([Json changes = const {}]) => {
    'id': 'PR7',
    'number': 7,
    'title': 'Title',
    'state': 'OPEN',
    'isDraft': false,
    'createdAt': '2026-12-01T10:00:00Z',
    'headRefName': 'fix',
    'headRefOid': 'abc',
    'baseRefName': 'main',
    'isCrossRepository': false,
    'headRepositoryOwner': {'login': 'acme-pay'},
    'totalCommentsCount': 3,
    'author': jonas,
    'repository': {
      'mergeCommitAllowed': true,
      'squashMergeAllowed': true,
      'rebaseMergeAllowed': false,
      'viewerDefaultMergeMethod': 'SQUASH',
      'deleteBranchOnMerge': false,
    },
    'reviewRequests': {'nodes': <Json>[]},
    'latestOpinionatedReviews': {'nodes': <Json>[]},
    'timelineItems': {'nodes': <Json>[]},
    ...changes,
  };

  Json asked(List<Json?> reviewers) => {
    'nodes': [
      for (final each in reviewers) {'requestedReviewer': each},
    ],
  };
  Json reviewed(Map<Json, String> states) => {
    'nodes': [
      for (final MapEntry(key: author, value: state) in states.entries)
        {'fullDatabaseId': '55', 'author': author, 'state': state},
    ],
  };
  const mapping = GitHubMapping(me: FakeGitHub.me);
  PullRequest mapped(Json changes, {bool isAskedAsTeam = false}) =>
      mapping.pullRequest(
        'acme-pay/api',
        pullRequest(changes),
        isAskedAsTeam: isAskedAsTeam,
      );
  const team = {'__typename': 'Team', 'combinedSlug': 'acme-pay/backend'};

  group('requests', () {
    test('send the token only to GitHub', () async {
      final asked = <http.Request>[];
      site.instead = (request, _) {
        asked.add(request);
        return request.url.host == 'files.example.com'
            ? http.Response('large file', 200)
            : http.Response(
                '',
                302,
                headers: {'location': 'https://files.example.com/large'},
              );
      };
      expect(await site.api.text(GitHubApi.url(['user'])), 'large file');
      expect(asked.first.headers['Authorization'], 'Bearer ghp_secret');
      expect(asked.last.headers.containsKey('Authorization'), isFalse);
    });

    test('ask for the open pull requests once for all tabs', () async {
      await Future.wait(PullRequestTab.values.map(provider.pullRequests));
      expect(site.requests.toSet(), {'OpenPullRequests'});
      final first = site.requests.length;
      await provider.pullRequests(PullRequestTab.all);
      expect(site.requests, hasLength(first * 2));
    });

    test('load what every file needs only once', () async {
      final revision = (await provider.pullRequest(id)).revision;
      final files = await provider.changedFiles(revision);
      final before = site.requests.length;
      for (final file in files) {
        await provider.fileDiff(revision, file);
      }
      expect(site.requests, hasLength(before));
      for (final file in files.where((each) => each.hasBothVersions)) {
        await provider.fileBytes(revision, file, FileSide.old);
      }
      expect(
        site.requests.where((each) => each.contains('/compare/')),
        hasLength(1),
      );
    });

    test('fail when the files are from another commit', () async {
      await expectLater(
        provider.changedFiles((id: id, commit: 'older')),
        throwsGitFailure(GitFailure.conflict),
      );
    });
  });

  group('failures', () {
    Future<GitException> failure(http.Response response) async {
      site.instead = (_, _) => response;
      try {
        await provider.decline(id);
      } on GitException catch (error) {
        return error;
      }
      fail('No error');
    }

    test('are told by their status', () async {
      const message = '{"message": "Why"}';
      for (final (response, expected) in [
        (http.Response(message, 401), GitFailure.signedOut),
        (http.Response(message, 403), GitFailure.noPermission),
        (http.Response(message, 404), GitFailure.notFound),
        (http.Response(message, 405), GitFailure.refused),
        (http.Response(message, 409), GitFailure.conflict),
        (http.Response(message, 422), GitFailure.refused),
        (http.Response(message, 429), GitFailure.rateLimited),
        (
          http.Response(message, 403, headers: {'x-ratelimit-remaining': '0'}),
          GitFailure.rateLimited,
        ),
        (
          http.Response(message, 403, headers: {'retry-after': '60'}),
          GitFailure.rateLimited,
        ),
      ]) {
        expect((await failure(response)).failure, expected);
      }
      expect(
        (await failure(http.Response('', 502))).message,
        contains('GitHub has a problem'),
      );
    });

    test('have the reason that GitHub gives', () async {
      for (final (body, expected) in [
        (
          {'message': 'Pull Request is not mergeable'},
          'Pull Request is not mergeable',
        ),
        (
          {
            'message': 'Unprocessable Entity',
            'errors': ['Can not approve your own pull request'],
          },
          'Can not approve your own pull request',
        ),
        (
          {
            'message': 'Validation Failed',
            'errors': [
              {'code': 'custom', 'message': 'line must be part of the diff'},
            ],
          },
          'line must be part of the diff',
        ),
        (
          {
            'message': 'Validation Failed',
            'errors': [
              {'code': 'invalid', 'field': 'title'},
            ],
          },
          'Validation Failed',
        ),
      ]) {
        expect((await failure(json(body, 422))).message, expected);
      }
    });

    test('of queries come with status 200', () async {
      for (final (type, expected) in [
        ('NOT_FOUND', GitFailure.notFound),
        ('FORBIDDEN', GitFailure.noPermission),
        ('INSUFFICIENT_SCOPES', GitFailure.noPermission),
        ('RATE_LIMITED', GitFailure.rateLimited),
        (null, GitFailure.refused),
      ]) {
        site.instead = (_, _) => json({
          'data': {'repository': null},
          'errors': [
            {'type': type, 'message': 'Why'},
          ],
        });
        await expectLater(provider.pullRequest(id), throwsGitFailure(expected));
      }
    });

    test('of a part leave the rest, but no builds are not made up', () async {
      http.Response partly(Json data, [String type = 'INSUFFICIENT_SCOPES']) =>
          json({
            'data': {
              'repository': {'pullRequest': data},
            },
            'errors': [
              {'type': type, 'message': 'Needs read:org'},
            ],
          });
      final found = {
        ...pullRequest({
          'reviewRequests': asked([null, jonas]),
        }),
        'body': '',
      };
      // Not only something that the token may not see.
      site.instead = (_, _) => partly(found, 'SOMETHING_ELSE');
      await expectLater(
        provider.pullRequest(id),
        throwsGitFailure(GitFailure.refused),
      );
      site.instead = (_, _) => partly(found);
      final loaded = await provider.pullRequest(id);
      expect(loaded.reviewers.single.person.name, 'jonas');
      site.instead = (_, _) => partly({'statusCheckRollup': null});
      await expectLater(
        provider.builds(id),
        throwsGitFailure(GitFailure.noPermission),
      );
    });

    test('never leave out pull requests without a word', () async {
      site.instead = (_, _) => json({
        'data': {
          'repository': {
            'pullRequests': {
              'nodes': [pullRequest(), null],
              'pageInfo': {'hasNextPage': false, 'endCursor': null},
            },
          },
        },
        'errors': [
          {'type': 'FORBIDDEN', 'message': 'Not accessible'},
        ],
      });
      await expectLater(
        provider.pullRequests(PullRequestTab.all),
        throwsGitFailure(GitFailure.noPermission),
      );
    });

    test('name a repository that is gone', () async {
      site.repositories = ['acme-pay/billing-api'];
      await expectLater(
        provider.pullRequests(PullRequestTab.all),
        throwsA(
          isA<GitException>().having(
            (e) => e.message,
            'message',
            contains('acme-pay/reports'),
          ),
        ),
      );
    });
  });

  group('reviewers', () {
    List<(String, ReviewState, bool)> of(PullRequest pullRequest) => [
      for (final Reviewer(:person, :state, :isAsked) in pullRequest.reviewers)
        (person.name, state, isAsked),
    ];

    test('are who was asked, and who reviewed', () {
      final it = mapped({
        'reviewRequests': asked([jonas, team]),
        'latestOpinionatedReviews': reviewed({
          me: 'APPROVED',
          user(3, 'ruta', 'Ruta V.'): 'CHANGES_REQUESTED',
        }),
        'timelineItems': asked([jonas, me]),
      });
      expect(of(it), [
        ('jonas', ReviewState.notReviewed, true),
        ('acme-pay/backend', ReviewState.notReviewed, true),
        ('Milda E.', ReviewState.approved, true),
        ('Ruta V.', ReviewState.changesRequested, false),
      ]);
      expect(it.isApprovedByMe, isTrue);
    });

    test('stay when they only comment', () {
      Json by(List<Json> people) => {
        'nodes': [
          for (final each in people) {'author': each},
        ],
      };
      expect(
        of(
          mapped({
            'timelineItems': asked([me]),
            // Authors comment on their own, and others without being asked.
            'latestReviews': by([me, jonas, user(3, 'asta')]),
          }),
        ),
        [('Milda E.', ReviewState.notReviewed, true)],
      );
      // For a team, which GitHub then forgets too.
      final inTeam = {
        'timelineItems': asked([team]),
        'latestReviews': by([me, user(3, 'asta')]),
      };
      expect(of(mapped(inTeam)).single.$1, 'Milda E.');
      expect(
        of(
          mapped({
            ...inTeam,
            'latestOpinionatedReviews': reviewed({me: 'APPROVED'}),
          }),
        ),
        [('Milda E.', ReviewState.approved, true)],
      );
    });

    test('stay when they take an approval back, if they were asked', () {
      final taken = reviewed({me: 'DISMISSED'});
      expect(
        of(
          mapped({
            'latestOpinionatedReviews': taken,
            'timelineItems': asked([me]),
          }),
        ),
        [('Milda E.', ReviewState.notReviewed, true)],
      );
      expect(of(mapped({'latestOpinionatedReviews': taken})), isEmpty);
    });

    test('count again when they were asked again', () {
      final it = mapped({
        'reviewRequests': asked([me]),
        'latestOpinionatedReviews': reviewed({me: 'APPROVED'}),
        'timelineItems': asked([me, me]),
      });
      expect(of(it), [('Milda E.', ReviewState.notReviewed, true)]);
    });

    test('can review for a team', () {
      final approved = mapped({
        'latestOpinionatedReviews': reviewed({me: 'APPROVED'}),
        'timelineItems': asked([team]),
      });
      expect(of(approved), [('Milda E.', ReviewState.approved, true)]);
      // Somebody else of the team still has to.
      final others = mapped({
        'reviewRequests': asked([team]),
        'latestOpinionatedReviews': reviewed({me: 'APPROVED'}),
        'timelineItems': asked([team]),
      }, isAskedAsTeam: true);
      expect(others.isApprovedByMe, isTrue);
    });

    test('include the user when their team was asked', () async {
      for (final asTeam in [team, null]) {
        site.instead = (_, name) => switch (name) {
          'OpenPullRequests' => json({
            'data': {
              'repository': {
                'pullRequests': page([
                  pullRequest({
                    'reviewRequests': asked([asTeam]),
                  }),
                  pullRequest({
                    'id': 'PR8',
                    'number': 8,
                    'reviewRequests': asked([asTeam]),
                  }),
                ]),
              },
            },
          }),
          'AskedForReview' => json({
            'data': {
              'search': page([
                {'id': 'PR8'},
              ]),
            },
          }),
          _ => null,
        };
        final found = await provider.pullRequests(PullRequestTab.reviewing);
        expect(found.map((each) => each.id.number).toSet(), {8});
        expect(
          site.sent['AskedForReview']!['search'],
          startsWith('is:pr is:open review-requested:@me repo:acme-pay/'),
        );
      }
    });
  });

  test('authors cannot approve their own', () {
    expect(mapped({}).canBeApproved, isTrue);
    expect(mapped({'author': me}).canBeApproved, isFalse);
  });

  test('a branch of a fork has its owner', () {
    expect(mapped({}).sourceBranch, 'fix');
    final fork = {
      'isCrossRepository': true,
      'headRepositoryOwner': {'login': 'jonas'},
    };
    expect(mapped(fork).sourceBranch, 'jonas:fix');
    expect(mapped({...fork, 'headRepositoryOwner': null}).sourceBranch, 'fix');
  });

  test('gives the merge strategies that the repository allows', () {
    final settings = pullRequest()['repository'] as Json;
    List<MergeStrategy> of(Json changes) => mapped({
      'repository': {...settings, ...changes},
    }).mergeStrategies;
    expect(of({}), [MergeStrategy.squash, MergeStrategy.mergeCommit]);
    expect(of({'squashMergeAllowed': false, 'rebaseMergeAllowed': true}), [
      MergeStrategy.mergeCommit,
      MergeStrategy.rebaseFastForward,
    ]);
  });

  test('builds are checks and statuses', () async {
    answer({
      'Builds': {
        'statusCheckRollup': {
          'contexts': page([
            for (final (status, conclusion) in [
              ('COMPLETED', 'SUCCESS'),
              ('COMPLETED', 'NEUTRAL'),
              ('COMPLETED', 'SKIPPED'),
              ('COMPLETED', 'TIMED_OUT'),
              ('COMPLETED', 'CANCELLED'),
              ('QUEUED', null),
            ])
              {
                '__typename': 'CheckRun',
                'name': '$conclusion',
                'status': status,
                'conclusion': conclusion,
              },
            for (final state in ['SUCCESS', 'ERROR', 'PENDING'])
              {
                '__typename': 'StatusContext',
                'context': 'ci/$state',
                'state': state,
              },
          ]),
        },
      },
    });
    expect(
      {
        for (final BuildResult(:name, :state) in await provider.builds(id))
          name: state,
      },
      {
        'SUCCESS': BuildState.passed,
        'NEUTRAL': BuildState.passed,
        'TIMED_OUT': BuildState.failed,
        'CANCELLED': BuildState.stopped,
        'null': BuildState.running,
        'ci/SUCCESS': BuildState.passed,
        'ci/ERROR': BuildState.failed,
        'ci/PENDING': BuildState.running,
      },
    );
  });

  group('merge checks', () {
    Json checks({
      String mergeable = 'MERGEABLE',
      String state = 'CLEAN',
      String? decision,
      int? protection,
      int? ruleset,
      int approvals = 0,
    }) => {
      'mergeable': mergeable,
      'mergeStateStatus': state,
      'reviewDecision': decision,
      'latestOpinionatedReviews': {
        'nodes': [
          for (var i = 0; i < approvals; i++) {'state': 'APPROVED'},
          {'state': 'DISMISSED'},
        ],
      },
      'baseRef': {
        'refUpdateRule': protection == null
            ? null
            : {'requiredApprovingReviewCount': protection},
        'rules': {
          'nodes': [
            {'parameters': <String, dynamic>{}},
            if (ruleset != null)
              {
                'parameters': {'requiredApprovingReviewCount': ruleset},
              },
          ],
        },
      },
    };

    test('know the approvals needed, and other rules', () {
      const waits = 'REVIEW_REQUIRED';
      for (final (json, needed, isBlocked) in [
        (checks(), 0, false),
        (checks(state: 'BEHIND'), 0, true),
        (checks(state: 'UNSTABLE'), 0, false),
        (checks(state: 'BLOCKED'), 0, true),
        (checks(state: 'BLOCKED', decision: waits, protection: 2), 2, false),
        (checks(state: 'BLOCKED', decision: waits, ruleset: 1), 1, false),
        // Such as one of a code owner.
        (
          checks(state: 'BLOCKED', decision: waits, ruleset: 1, approvals: 1),
          1,
          true,
        ),
        (checks(state: 'BLOCKED', decision: waits), null, true),
      ]) {
        expect(GitHubMapping.mergeChecks(json), (
          approvalsNeeded: needed,
          hasConflicts: false,
          isBlocked: isBlocked,
        ));
      }
    });

    test('ask again while GitHub looks for conflicts', () async {
      var unknown = 2;
      site.instead = (_, name) => json({
        'data': {
          'repository': {
            'pullRequest': checks(
              mergeable: unknown-- > 0 ? 'UNKNOWN' : 'CONFLICTING',
            ),
          },
        },
      });
      expect((await provider.mergeChecks(id)).hasConflicts, isTrue);
      expect(site.requests, hasLength(3));
      unknown = 100;
      expect((await provider.mergeChecks(id)).hasConflicts, isNull);
      expect(site.requests, hasLength(7));
    });
  });

  group('files', () {
    Json file(Json changes) => {
      'sha': 'a1',
      'filename': 'lib/a.dart',
      'status': 'modified',
      'additions': 1,
      'deletions': 1,
      'changes': 2,
      'patch': '@@ -1 +1 @@\n-old\n+new',
      ...changes,
    };
    Json without(Json changes) =>
        file({'additions': 0, 'deletions': 0, 'changes': 0, ...changes})
          ..remove('patch');

    test('without a diff are binary, empty or only renamed', () {
      ChangedFile of(Json json) => GitHubMapping.changedFile(json);
      expect(of(file({})).isBinary, isFalse);
      expect(of(without({})).isBinary, isTrue);
      expect(of(without({'status': 'added'})).isBinary, isTrue);
      const empty = 'e69de29bb2d1d6434b8b29ae775ad8c2e48c5391';
      expect(of(without({'status': 'added', 'sha': empty})).isBinary, isFalse);
      final renamed = of(
        without({'status': 'renamed', 'previous_filename': 'b.dart'}),
      );
      expect(
        (renamed.isBinary, renamed.oldPath, renamed.change),
        (false, 'b.dart', FileChange.renamed),
      );
    });

    test('change their fingerprint with their diff', () {
      String of(Json json) => GitHubMapping.changedFile(json).fingerprint;
      final before = of(file({}));
      // The same change at another place, after a change of another branch.
      expect(
        of(file({'sha': 'b2', 'patch': '@@ -9 +9 @@\n-old\n+new'})),
        before,
      );
      expect(of(file({'patch': '@@ -1 +1 @@\n-old\n+newer'})), isNot(before));
      expect(of(without({})), isNot(of(without({'sha': 'b2'}))));
    });

    /// Answers with these changes of the two branches. The source branch gets
    /// the commit [then] while the files load.
    void branches(
      List<Json> ours,
      List<Json> theirs, {
      int? count,
      String then = _head,
    }) {
      var isFirst = true;
      site.instead = (request, _) {
        final path = request.url.path;
        if (path.endsWith('/files')) {
          return http.Response(
            jsonEncode([
              for (final each in ours)
                {
                  ...each,
                  'contents_url':
                      'https://api.github.com/x?ref='
                      '${each['status'] == 'removed' ? 'base' : _head}',
                },
            ]),
            200,
          );
        }
        if (path.contains('/compare/')) {
          return request.headers['Accept'] == GitHubApi.asDiff
              ? http.Response(
                  'diff --git a/lib/a.dart b/lib/a.dart\n'
                  '--- a/lib/a.dart\n+++ b/lib/a.dart\n@@ -1 +1 @@\n-a\n+b\n',
                  200,
                )
              : json({'files': theirs});
        }
        if (path.endsWith('/pulls/482')) {
          final head = isFirst ? _head : then;
          isFirst = false;
          return json({
            'changed_files': count ?? ours.length,
            'head': {'sha': head},
            'base': {'sha': 'base', 'ref': 'main'},
          });
        }
        return null;
      };
    }

    test('load also when the first or all are deleted', () async {
      const revision = (id: id, commit: _head);
      final gone = file({'status': 'removed', 'filename': 'lib/0.dart'});
      branches([gone, file({})], []);
      expect(await provider.changedFiles(revision), hasLength(2));
      branches([gone], []);
      expect(await provider.changedFiles(revision), hasLength(1));
      branches([gone], [], then: 'newer');
      await expectLater(
        provider.changedFiles(revision),
        throwsGitFailure(GitFailure.conflict),
      );
    });

    test('are not shown when GitHub leaves some out', () async {
      final all = [
        for (var i = 0; i < 3000; i++) file({'filename': '$i.dart'}),
      ];
      branches(all, []);
      expect(
        await provider.changedFiles((id: id, commit: _head)),
        hasLength(3000),
      );
      branches(all, [], count: 3001);
      await expectLater(
        provider.changedFiles((id: id, commit: _head)),
        throwsGitFailure(GitFailure.tooLarge),
      );
    });

    test('conflict when both branches changed the same lines', () async {
      final other = {'sha': 'b2', 'patch': '@@ -1 +1 @@\n-old\n+other'};
      final elsewhere = {'sha': 'b2', 'patch': '@@ -9 +9 @@\n-old\n+other'};
      for (final (ours, theirs, isConflict) in [
        (file({}), file(other), true),
        (file({}), file(elsewhere), false),
        // The same change in both.
        (file({}), file({}), false),
        (file({}), file({...other, 'filename': 'lib/c.dart'}), false),
        (file({'status': 'removed'}), file(other), true),
        (file({}), file({'status': 'removed'}), true),
        (file({'status': 'removed'}), file({'status': 'removed'}), false),
        (without({}), without({'sha': 'b2'}), true),
        // Renamed there, and changed here.
        (
          file({}),
          without({
            'status': 'renamed',
            'filename': 'lib/b.dart',
            'previous_filename': 'lib/a.dart',
          }),
          false,
        ),
      ]) {
        branches([ours], [theirs]);
        expect(
          await provider.conflictingFiles(id),
          isConflict ? {'lib/a.dart'} : isEmpty,
          reason: '$ours $theirs',
        );
      }
    });

    test('are not compared when GitHub leaves some out', () async {
      branches(
        [file({})],
        [
          for (var i = 0; i < 300; i++) file({'filename': '$i.dart'}),
        ],
      );
      await expectLater(
        provider.conflictingFiles(id),
        throwsGitFailure(GitFailure.tooLarge),
      );
    });

    test('can be submodules, which have no content', () async {
      const revision = (id: id, commit: _head);
      branches([
        file({
          'filename': 'tools/x',
          'sha': 'b2',
          'blob_url': null,
          'patch': '@@ -1 +1 @@\n-Subproject commit a1\n+Subproject commit b2',
        }),
      ], []);
      final [changed] = await provider.changedFiles(revision);
      expect(
        FileDiff.parse(
          await provider.fileDiff(revision, changed),
        ).leadsTo(splitLines(await provider.fileContent(revision, changed))),
        isTrue,
      );
    });

    test('too large for the list come from the whole diff', () async {
      branches([file({})..remove('patch')], []);
      final changed = await provider.changedFiles((id: id, commit: _head));
      expect(
        await provider.fileDiff((id: id, commit: _head), changed.single),
        contains('@@'),
      );
      final before = site.instead!;
      site.instead = (request, name) =>
          request.headers['Accept'] == GitHubApi.asDiff
          ? http.Response('{"message": "Too many lines"}', 406)
          : before(request, name);
      await expectLater(
        provider.fileDiff((id: id, commit: _head), changed.single),
        throwsGitFailure(GitFailure.tooLarge),
      );
    });
  });

  group('comments', () {
    Json comment(int number, String body, {Json? author, String? state}) => {
      'fullDatabaseId': '$number',
      'publishedAt': '2026-12-01T10:00:0${number % 10}Z',
      'body': body,
      'author': author ?? jonas,
      'state': ?state,
    };
    Json thread(Json changes, List<Json> comments) => {
      'id': 'T1',
      'isResolved': false,
      'isOutdated': false,
      'path': 'lib/a.dart',
      'subjectType': 'LINE',
      'diffSide': 'RIGHT',
      'startDiffSide': null,
      'line': 12,
      'startLine': null,
      'originalLine': 10,
      'originalStartLine': null,
      ...changes,
      'comments': page(comments),
    };
    Future<List<Comment>> load({
      List<Json> comments = const [],
      List<Json> reviews = const [],
      List<Json> threads = const [],
    }) {
      answer({
        'Comments': {'comments': page(comments)},
        'Reviews': {'reviews': page(reviews)},
        'Threads': {'reviewThreads': page(threads)},
      });
      return provider.comments(id);
    }

    test('come from three places, oldest first', () async {
      final all = await load(
        comments: [comment(3, 'General\r\ntext')],
        reviews: [
          comment(2, 'Looks good', state: 'APPROVED'),
          comment(4, '', state: 'COMMENTED'),
          comment(5, 'Not sent yet', state: 'PENDING'),
        ],
        threads: [
          thread(
            {'isResolved': true},
            [
              comment(1, 'Why?', state: 'SUBMITTED'),
              comment(6, 'Because', author: me, state: 'SUBMITTED'),
              comment(7, 'Not sent yet', author: me, state: 'PENDING'),
            ],
          ),
          thread({}, [comment(8, 'Not sent yet', state: 'PENDING')]),
        ],
      );
      expect(
        [
          for (final each in all)
            (each.id, each.text, each.canBeAnswered, each.canBeDeleted),
        ],
        [
          ('code:1', 'Why?', true, true),
          ('review:2', 'Looks good', false, false),
          ('issue:3', 'General\ntext', false, true),
          ('code:6', 'Because', true, true),
        ],
      );
      final [first, _, _, answer] = all;
      expect((first.isResolved, answer.isResolved), (true, false));
      expect((first.replyTo, answer.replyTo), (null, 'code:1'));
      expect((first.author.isMe, answer.author.isMe), (false, true));
    });

    test('have their place', () async {
      const path = 'lib/a.dart';
      FileLines now(int first, int last) =>
          (side: FileSide.now, first: first, last: last);
      for (final (changes, lines, isOutdated) in [
        (<String, dynamic>{}, now(12, 12), false),
        ({'startLine': 9, 'startDiffSide': 'RIGHT'}, now(9, 12), false),
        // Starts at a removed line, which has another number.
        ({'startLine': 50, 'startDiffSide': 'LEFT'}, now(12, 12), false),
        (
          {'diffSide': 'LEFT'},
          (side: FileSide.old, first: 12, last: 12),
          false,
        ),
        ({'line': null, 'isOutdated': true}, now(10, 10), true),
        ({'subjectType': 'FILE', 'line': null}, null, false),
      ]) {
        final [found] = await load(
          threads: [
            thread(changes, [comment(1, 'Why?', state: 'SUBMITTED')]),
          ],
        );
        expect(found.place, (path: path, lines: lines), reason: '$changes');
        expect(found.isOutdated, isOutdated);
      }
    });

    test('are changed where they are', () async {
      await load(
        comments: [comment(3, 'General', author: me)],
        reviews: [comment(2, 'Looks good', author: me, state: 'APPROVED')],
        threads: [
          thread({}, [comment(1, 'Why?', author: me, state: 'SUBMITTED')]),
        ],
      );
      site.instead = (request, _) =>
          request.url.path == '/graphql' ? null : json({'id': 1});
      const start = '/repos/acme-pay/billing-api';
      for (final (comment, expected) in [
        ('issue:3', 'PATCH $start/issues/comments/3'),
        ('review:2', 'PUT $start/pulls/482/reviews/2'),
        ('code:1', 'PATCH $start/pulls/comments/1'),
      ]) {
        final changed = await provider.editComment(id, comment, 'Better');
        expect((changed.id, changed.text), (comment, 'Better'));
        expect(site.requests.last, expected);
        expect(site.sent[expected], {'body': 'Better'});
      }
    });

    test('do not become a part of a review that is not submitted', () async {
      final [first, ...] = (await provider.comments(
        id,
      )).where((each) => each.place != null).toList();
      site.hasStartedReview = true;
      for (final send in [
        () => provider.addComment(id, 'Text', replyTo: first.id),
        () => provider.addComment(id, 'Text', place: first.place),
      ]) {
        site.requests.clear();
        await expectLater(send(), throwsGitFailure(GitFailure.refused));
        expect(site.requests, ['BeforeComment']);
      }
      // Those on the pull request are not in reviews.
      await provider.addComment(id, 'Text');
    });

    test('are sent with their place and the latest commit', () async {
      final revision = (await provider.pullRequest(id)).revision;
      const name = 'POST /repos/acme-pay/billing-api/pulls/482/comments';
      final path = (await provider.changedFiles(revision)).first.path;
      for (final (lines, expected) in [
        (null, {'subject_type': 'file'}),
        ((side: FileSide.old, first: 2, last: 2), {'line': 2, 'side': 'LEFT'}),
        (
          (side: FileSide.now, first: 1, last: 2),
          {'line': 2, 'side': 'RIGHT', 'start_line': 1, 'start_side': 'RIGHT'},
        ),
      ]) {
        await provider.addComment(
          id,
          'Text',
          place: (path: path, lines: lines),
          commit: revision.commit,
        );
        expect(site.sent[name], {
          'body': 'Text',
          'commit_id': revision.commit,
          'path': path,
          ...expected,
        });
      }
    });

    test('of a long thread all load', () async {
      final revision = (await provider.pullRequest(id)).revision;
      final path = (await provider.changedFiles(revision)).first.path;
      final first = await provider.addComment(
        id,
        '1',
        place: (path: path, lines: null),
      );
      for (var i = 2; i <= 6; i++) {
        await provider.addComment(id, '$i', replyTo: first.id);
      }
      final answers = (await provider.comments(
        id,
      )).where((each) => each.replyTo == first.id);
      expect(answers.map((each) => each.text), ['2', '3', '4', '5', '6']);
      expect(site.requests, contains('ThreadComments'));
    });
  });

  group('merging', () {
    const merge = 'PUT /repos/acme-pay/billing-api/pulls/482/merge';

    Future<MergeResult> mergeIt({
      String? message,
      bool deletesSourceBranch = false,
    }) async {
      await provider.setApproved(id, isApproved: true);
      return provider.merge(id, (
        strategy: MergeStrategy.squash,
        message: message,
        deletesSourceBranch: deletesSourceBranch,
      ));
    }

    test('sends the message in two parts', () async {
      expect(
        await mergeIt(message: 'Title (#482)\n\nApproved by: Jonas\nand Ruta'),
        MergeResult.merged,
      );
      expect(site.sent[merge]!..remove('sha'), {
        'merge_method': 'squash',
        'commit_title': 'Title (#482)',
        'commit_message': 'Approved by: Jonas\nand Ruta',
      });
    });

    test('leaves the message to GitHub when there is none', () async {
      await mergeIt();
      expect(site.sent[merge]!.keys, ['merge_method', 'sha']);
    });

    test('deletes the branch unless GitHub does that itself', () async {
      final branch = pullRequest()['repository'] as Json;
      for (final (deletesItself, isFork, deletes) in [
        (false, false, true),
        (true, false, false),
        // GitHub leaves the branches of forks.
        (true, true, true),
      ]) {
        final it = mapped({
          'isCrossRepository': isFork,
          'repository': {...branch, 'deleteBranchOnMerge': deletesItself},
        });
        expect(it.mustDeleteSourceBranch, !deletes);
        expect(it.deletesSourceBranch, !deletes);
        site.requests.clear();
        site.instead = (_, name) => switch (name) {
          'Current' => json({
            'data': {
              'repository': {
                'pullRequest': {
                  'id': 'PR',
                  'headRefOid': 'abc',
                  'isMergeQueueEnabled': false,
                  'isCrossRepository': isFork,
                  'headRef': {'id': 'branch'},
                  'repository': {
                    ...branch,
                    'deleteBranchOnMerge': deletesItself,
                  },
                },
              },
            },
          }),
          merge => json({'merged': true}),
          // It is merged all the same.
          'DeleteBranch' => json({
            'errors': [
              {'type': 'FORBIDDEN', 'message': 'Not yours'},
            ],
          }),
          _ => null,
        };
        expect(
          await provider.merge(id, (
            strategy: MergeStrategy.squash,
            message: null,
            deletesSourceBranch: true,
          )),
          MergeResult.merged,
        );
        expect(site.requests.contains('DeleteBranch'), deletes);
      }
    });

    test('joins a merge queue', () async {
      site.demo.hasMergeQueue = true;
      expect(await mergeIt(), MergeResult.queued);
      expect(site.requests, contains('Enqueue'));
      expect(site.requests, isNot(contains(merge)));
    });
  });

  group('the connection', () {
    GitHubConnection connect([String token = FakeGitHub.token]) =>
        GitHubConnection(site.client, token: token);

    test('knows whose token it is', () async {
      final account = await connect().account();
      expect(
        (account.login, account.name, account.personId),
        ('milda', 'Milda E.', FakeGitHub.me),
      );
      site.instead = (_, _) => json({'login': 'milda', 'id': 1, 'name': null});
      expect((await connect().account()).name, 'milda');
      site.instead = null;
      await expectLater(
        connect('wrong').account(),
        throwsGitFailure(GitFailure.signedOut),
      );
    });

    test('groups all repositories by their owner', () async {
      final connection = connect();
      expect(await connection.workspaces(), ['acme-pay', 'milda']);
      expect(await connection.repositories('milda'), ['milda/notes']);
      expect(
        await connection.repositories('acme-pay'),
        site.repositories.where((each) => each.startsWith('acme-pay/')),
      );
      // Three pages, once.
      expect(site.requests, hasLength(3));
    });

    test('loads the repositories again after a failure', () async {
      final connection = connect();
      site.instead = (_, _) => http.Response('', 502);
      await expectLater(
        connection.repositories('milda'),
        throwsGitFailure(GitFailure.refused),
      );
      site.instead = null;
      expect(await connection.repositories('milda'), ['milda/notes']);
    });
  });
}
