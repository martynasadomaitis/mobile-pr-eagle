import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pr_eagle/core/models.dart';
import 'package:pr_eagle/git_providers/bitbucket/bitbucket_api.dart';
import 'package:pr_eagle/git_providers/bitbucket/bitbucket_git_provider.dart';
import 'package:pr_eagle/git_providers/diff_files.dart';
import 'package:pr_eagle/git_providers/bitbucket/mentions.dart';
import 'package:pr_eagle/git_providers/git_provider.dart';
import 'package:pr_eagle/git_providers/site_api.dart';

import '../support/fake_bitbucket.dart';
import 'git_provider_tests.dart';

const id = (repository: 'acme-pay/billing-api', number: 482);
const revision = (id: id, commit: 'c0ffee482');

/// Never answers, as on a phone that has just lost its connection.
class _SilentClient extends http.BaseClient {
  int aborted = 0;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) {
    final trigger = (request as http.Abortable).abortTrigger!;
    unawaited(trigger.then((_) => aborted++));
    return Completer<http.StreamedResponse>().future;
  }
}

/// Answers of the kind that Bitbucket gives, which the demo does not have.
void main() {
  late FakeBitbucket site;
  late BitbucketGitProvider provider;

  setUp(() {
    site = FakeBitbucket();
    provider = BitbucketGitProvider(
      site.api,
      me: FakeBitbucket.me,
      repositories: ['acme-pay/billing-api', 'acme-pay/reports'],
      mergeCheckDelay: Duration.zero,
    );
  });

  void answer(Map<String, Object> answers) => site.instead = (request) {
    final path = request.url.path.replaceFirst('/2.0', '');
    final found = answers['${request.method} $path'];
    return switch (found) {
      null => null,
      final http.Response response => response,
      _ => http.Response.bytes(utf8.encode(jsonEncode(found)), 200),
    };
  };
  const path = '/repositories/acme-pay/billing-api/pullrequests/482';

  test('has every pull request of the demo', () async {
    provider = BitbucketGitProvider(
      site.api,
      me: FakeBitbucket.me,
      repositories: [
        for (final name in site.repositories['acme-pay']!) 'acme-pay/$name',
      ],
    );
    for (final PullRequest(:id) in await site.demo.pullRequests(
      PullRequestTab.all,
    )) {
      final expected = await site.demo.mergeChecks(id);
      expect(await provider.mergeChecks(id), (
        approvalsNeeded: expected.approvalsNeeded ?? 0,
        hasConflicts: expected.hasConflicts,
        isBlocked: expected.isBlocked,
      ));
    }
    for (final tab in PullRequestTab.values) {
      final expected = await site.demo.pullRequests(tab);
      final got = await provider.pullRequests(tab);
      expect(got.map((p) => p.id), expected.map((p) => p.id));
    }
    expect(provider.workspaceLabel, 'Bitbucket / acme-pay');
  });

  group('requests', () {
    test('ask for the open pull requests once for all tabs', () async {
      await Future.wait(PullRequestTab.values.map(provider.pullRequests));
      expect(site.requests, hasLength(2));
      await provider.pullRequests(PullRequestTab.all);
      expect(site.requests, hasLength(4));
    });

    test('do not join a list that is older than a change', () async {
      final before = provider.pullRequests(PullRequestTab.all);
      final declining = provider.decline(id);
      await declining;
      final after = await provider.pullRequests(PullRequestTab.all);
      await before;
      expect(after.map((p) => p.id), isNot(contains(id)));
      expect(site.requests, hasLength(5));
    });

    testWidgets('wait for their turn, with the latest first', (tester) async {
      final asked = <String>[];
      final answers = <Completer<http.Response>>[];
      final api = BitbucketApi(
        MockClient((request) {
          asked.add(request.url.pathSegments.last);
          answers.add(Completer());
          return answers.last.future;
        }),
        email: 'a',
        token: 'b',
      );
      var failed = 0, done = 0;
      for (var i = 1; i <= 10; i++) {
        unawaited(
          api
              .text(BitbucketApi.url(['$i']))
              .then<void>((_) => done++, onError: (_) => failed++),
        );
      }
      await tester.pump(const Duration(seconds: 50));
      expect(asked, [for (var i = 1; i <= 8; i++) '$i']);
      for (final each in answers.toList()) {
        each.complete(http.Response('', 200));
      }
      // Waiting does not count for the longest time that they can take.
      await tester.pump(const Duration(seconds: 50));
      expect(asked.skip(8), ['10', '9']);
      expect((done, failed), (8, 0));
      await tester.pump(const Duration(seconds: 10));
      expect(failed, 2);
    });

    testWidgets('end when there is no answer', (tester) async {
      final client = _SilentClient();
      final api = BitbucketApi(client, email: 'a', token: 'b');
      Object? error;
      unawaited(
        api
            .text(BitbucketApi.url(['user']))
            .then<void>((_) {}, onError: (Object e) => error = e),
      );
      await tester.pump(const Duration(seconds: 59));
      expect((error, client.aborted), (null, 0));
      await tester.pump(const Duration(seconds: 1));
      expect((error! as GitException).failure, GitFailure.offline);
      expect(client.aborted, 1);
    });

    test('load every diff with the files', () async {
      final files = await provider.changedFiles(revision);
      final before = site.requests.length;
      for (final file in files) {
        expect(await provider.fileDiff(revision, file), isNotEmpty);
      }
      expect(site.requests, hasLength(before));
    });

    test('send the token only to Bitbucket', () async {
      final asked = <http.Request>[];
      const link = 'https://files.example.com/large?signature=1';
      site.instead = (request) {
        asked.add(request);
        if (request.url.host == 'files.example.com') {
          return http.Response('large file', 200);
        }
        return request.url.pathSegments.contains('src')
            ? http.Response('', 302, headers: {'location': link})
            : null;
      };
      final file = (await provider.changedFiles(revision)).first;
      expect(await provider.fileContent(revision, file), 'large file');
      for (final request in asked) {
        expect(
          request.headers.containsKey('Authorization'),
          request.url.host == 'api.bitbucket.org',
        );
      }
      expect(asked.last.url, Uri.parse(link));
    });

    test('never go over an unsafe connection', () async {
      site.instead = (_) => http.Response(
        '',
        302,
        headers: {'location': 'http://api.bitbucket.org/2.0/user'},
      );
      await expectLater(
        site.api.text(BitbucketApi.url(['user'])),
        throwsFormatException,
      );
      expect(site.requests, hasLength(1));
    });

    test('are not sent without a token', () async {
      final api = BitbucketApi(site.client, email: '', token: '');
      await expectLater(
        api.text(BitbucketApi.url(['user'])),
        throwsGitFailure(GitFailure.signedOut),
      );
      expect(site.requests, isEmpty);
    });
  });

  group('failures', () {
    Future<GitException> failure(int status, [String body = '']) async {
      site.instead = (_) => http.Response(body, status);
      try {
        await provider.builds(id);
      } on GitException catch (error) {
        return error;
      }
      fail('No error for $status');
    }

    String error(Object message) => jsonEncode({
      'type': 'error',
      'error': message is Map ? message : {'message': message},
    });

    test('are told by their status', () async {
      for (final (status, expected) in [
        (400, GitFailure.refused),
        (401, GitFailure.signedOut),
        (403, GitFailure.noPermission),
        (404, GitFailure.notFound),
        (409, GitFailure.conflict),
        (429, GitFailure.rateLimited),
        (500, GitFailure.refused),
        (555, GitFailure.tooLarge),
      ]) {
        final got = await failure(status, '<html>Not JSON</html>');
        expect(got.failure, expected, reason: '$status');
        expect(got.message, isNot(contains('html')));
      }
      expect((await failure(503)).message, contains('has a problem'));
    });

    test('have the reason that Bitbucket gives', () async {
      expect(
        (await failure(400, error('Resolve the tasks.'))).message,
        'Resolve the tasks.',
      );
      final scopes = error({
        'message': 'Your credentials lack one or more privilege scopes.',
        'detail': {
          'granted': ['read:user:bitbucket'],
          'required': ['read:pullrequest:bitbucket'],
        },
      });
      expect(
        (await failure(403, scopes)).message,
        endsWith('Needed: read:pullrequest:bitbucket.'),
      );
    });

    test('without a connection', () async {
      for (final Object error in [
        const SocketException('No route'),
        http.ClientException('Closed'),
        const HandshakeException(),
      ]) {
        site.instead = (_) => throw error;
        await expectLater(
          provider.builds(id),
          throwsGitFailure(GitFailure.offline),
        );
      }
    });

    test('name the missing permission', () async {
      answer({
        'GET /repositories/acme-pay/reports/pullrequests': http.Response(
          error('Your credentials lack a scope.'),
          403,
        ),
      });
      await expectLater(
        provider.pullRequests(PullRequestTab.all),
        throwsA(
          isA<GitException>().having(
            (e) => e.message,
            'message',
            'acme-pay/reports: Your credentials lack a scope.',
          ),
        ),
      );
    });

    test('name a repository that is gone', () async {
      answer({
        'GET /repositories/acme-pay/reports/pullrequests': http.Response(
          '',
          404,
        ),
      });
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

    test('when the answer is too large', () async {
      site.instead = (_) => http.Response('x' * (21 * 1024 * 1024), 200);
      expect(provider.builds(id), throwsGitFailure(GitFailure.tooLarge));
    });
  });

  test('merge checks can be unknown', () async {
    Future<MergeChecks> checks(List<Json> values) {
      answer({
        'GET $path/mergeability/checks': {'values': values},
      });
      return provider.mergeChecks(id);
    }

    const git = 'git_mergeability_check';
    expect(await checks([]), (
      approvalsNeeded: null,
      hasConflicts: null,
      isBlocked: false,
    ));
    expect(
      await checks([
        {'type': 'merge_queue_check', 'status': 'PASSED'},
      ]),
      (approvalsNeeded: null, hasConflicts: null, isBlocked: false),
    );
    for (final (status, reason, expected) in [
      ('UNKNOWN', null, null),
      ('FAILED', 'merge_impossible', null),
      ('FAILED', 'conflicts', true),
      ('PASSED', 'clean', false),
    ]) {
      expect(
        await checks([
          {'type': git, 'status': status, 'reason': ?reason},
        ]),
        (approvalsNeeded: 0, hasConflicts: expected, isBlocked: false),
      );
    }
  });

  test('merge checks count every rule', () async {
    // From a real answer, but with a second rule for approvals.
    Json rule(String kind, Json requirement, {bool blocking = false}) => {
      'type': 'standard_merge_check',
      'status': blocking ? 'FAILED' : 'PASSED',
      'required': true,
      'blocking': blocking,
      'check': {'type': 'standard_merge_check_definition', 'kind': kind},
      'requirement': requirement,
    };
    Future<MergeChecks> checks({required bool hasOpenTasks}) {
      answer({
        'GET $path/mergeability/checks': {
          'values': [
            {'type': 'git_mergeability_check', 'status': 'PASSED'},
            rule('minimum_approvals', {'minimum_approvals': 2}, blocking: true),
            rule('minimum_approvals', {'minimum_approvals': 1}),
            rule('resolved_tasks', {
              'unresolved_tasks_allowed': false,
            }, blocking: hasOpenTasks),
          ],
        },
      });
      return provider.mergeChecks(id);
    }

    expect(await checks(hasOpenTasks: true), (
      approvalsNeeded: 2,
      hasConflicts: false,
      isBlocked: true,
    ));
    expect(await checks(hasOpenTasks: false), (
      approvalsNeeded: 2,
      hasConflicts: false,
      isBlocked: false,
    ));
  });

  group('pull requests', () {
    test('can miss their author, reviews and branch settings', () async {
      answer({
        'GET $path': {
          'id': 482,
          'title': 'Old',
          'description': null,
          'state': 'SUPERSEDED',
          'created_on': '2026-12-22T20:32:38.392504+00:00',
          'comment_count': 0,
          'author': null,
          'source': {
            'branch': {'name': 'gone'},
            'commit': null,
          },
          'destination': {
            'branch': {'name': 'main'},
          },
          'reviewers': [
            {'uuid': '{a}', 'display_name': 'Ann'},
          ],
          'participants': [
            {'user': null, 'state': 'approved'},
            {
              'user': {'uuid': '{b}', 'display_name': 'Ben'},
              'state': 'changes_requested',
            },
          ],
        },
      });
      final it = await provider.pullRequest(id);
      expect(it.state, PullRequestState.declined);
      expect((it.author.name, it.author.isMe), ('Former user', false));
      expect(it.createdOn, DateTime.utc(2026, 12, 22, 20, 32, 38, 392, 504));
      expect(it.mergeStrategies, [MergeStrategy.mergeCommit]);
      expect(it.reviewers.map((r) => (r.person.name, r.state, r.isAsked)), [
        ('Ann', ReviewState.notReviewed, true),
        ('Ben', ReviewState.changesRequested, false),
      ]);
    });

    test('keep the reviewers when edited', () async {
      final sent = <Object?>[];
      site.instead = (request) {
        if (request.method == 'PUT') sent.add(jsonDecode(request.body));
        return null;
      };
      await provider.editPullRequest(id, title: 'A', description: 'B');
      expect((sent.single! as Map)['reviewers'], hasLength(2));
    });

    test('are not changed by a redirect or a timeout', () async {
      for (final (status, message) in [
        (301, 'did not do this'),
        (555, 'took too long'),
      ]) {
        site.instead = (_) => http.Response(
          '',
          status,
          headers: {'location': 'https://api.bitbucket.org/2.0/other'},
        );
        await expectLater(
          provider.decline(id),
          throwsA(
            isA<GitException>().having(
              (e) => e.message,
              'message',
              contains(message),
            ),
          ),
        );
      }
    });

    test('are queued when merging takes long', () async {
      site.demo
        ..hasMergeQueue = true
        ..queueTime = const Duration(hours: 1);
      await provider.setApproved(id, isApproved: true);
      Future<MergeResult> merge() => provider.merge(id, (
        strategy: MergeStrategy.squash,
        message: null,
        deletesSourceBranch: true,
      ));
      expect(await merge(), MergeResult.queued);
      site.demo.queueTime = Duration.zero;
      expect(await merge(), MergeResult.merged);
    });
  });

  group('files', () {
    test('of another commit are not mixed up', () async {
      await expectLater(
        provider.changedFiles((id: id, commit: 'abc')),
        throwsGitFailure(GitFailure.conflict),
      );
      // Bitbucket shortens some commits.
      await provider.changedFiles((id: id, commit: 'c0ffee482abcdef'));
    });

    test('of a fork are read from there', () async {
      await provider.pullRequest(id);
      answer({
        'GET $path/diffstat': http.Response(
          '',
          302,
          headers: {
            'location':
                'https://api.bitbucket.org/2.0/repositories/acme-pay/billing-api'
                '/diffstat/rasa/fork:c0ffee482%0Dd35717a71074'
                '?from_pullrequest_id=482&topic=true',
          },
        ),
      });
      final file = (await provider.changedFiles(revision)).first;
      await provider.fileContent(revision, file).then((_) {}, onError: (_) {});
      expect(
        site.requests.last,
        'GET /repositories/rasa/fork/src/c0ffee482/${file.path}',
      );
      // What the other branch changed is the same comparison in reverse.
      final asked = <Uri>[];
      site.instead = (request) {
        if (!request.url.path.contains('/diff/')) return null;
        asked.add(request.url);
        return http.Response('', 200);
      };
      expect(await provider.destinationDiff(revision, file), '');
      site.instead = null;
      expect(asked.single.pathSegments.skip(1), [
        'repositories',
        'rasa',
        'fork',
        'diff',
        'acme-pay',
        'billing-api:d35717a71074\rc0ffee482',
      ]);
      expect(asked.single.queryParameters, {
        'topic': 'true',
        'path': file.path,
      });
      // Also one that did not change. The old ones are where the branches
      // parted.
      for (final (side, address) in [
        (FileSide.now, 'rasa/fork/src/c0ffee482'),
        (FileSide.old, 'acme-pay/billing-api/src/ba5e482'),
      ]) {
        await provider
            .repositoryFile(revision, 'docs/a b.png', side)
            .then((_) {}, onError: (_) {});
        expect(site.requests.last, 'GET /repositories/$address/docs/a%20b.png');
      }
    });

    test('have their own diffs when all together are too large', () async {
      final whole = await provider.changedFiles(revision);
      final paths = <Object?>[];
      site.instead = (request) {
        if (!request.url.pathSegments.contains('diff')) return null;
        final path = request.url.queryParametersAll['path'];
        paths.add(path);
        return path == null ? http.Response('', 555) : null;
      };
      final files = await provider.changedFiles(revision);
      expect(files.first.fingerprint, isNot(whole.first.fingerprint));
      final file = files.first;
      expect(
        fingerprintOf(await provider.fileDiff(revision, file)),
        whole.first.fingerprint,
      );
      await provider.fileDiff(
        revision,
        const ChangedFile(
          path: 'new.ts',
          oldPath: 'old.ts',
          change: FileChange.renamed,
          fingerprint: '',
        ),
      );
      expect(paths, [
        null,
        [file.path],
        ['old.ts', 'new.ts'],
      ]);
    });
  });

  test('a short problem does not make files look unreviewed', () async {
    site.instead = (request) => request.url.pathSegments.contains('diff')
        ? http.Response('', 503)
        : null;
    await expectLater(
      provider.changedFiles(revision),
      throwsGitFailure(GitFailure.refused),
    );
  });

  group('comments', () {
    Json comment(
      int id, {
      String text = 'Text',
      int? parent,
      Json? inline,
      bool isDeleted = false,
      bool isPending = false,
      String html = '',
    }) => {
      'id': id,
      'deleted': isDeleted,
      'pending': isPending,
      'created_on': '2026-12-22T20:32:38.392504+00:00',
      'content': {'raw': text, 'html': html},
      'user': {'uuid': '{a}', 'display_name': 'Ann'},
      if (parent != null) 'parent': {'id': parent},
      'inline': ?inline,
    };
    Json inline({int? from, int? to, int? startFrom, int? startTo}) => {
      'path': 'a.ts',
      'from': from,
      'to': to,
      'start_from': startFrom,
      'start_to': startTo,
    };
    Future<List<Comment>> load(List<Json> comments) {
      answer({
        'GET $path/comments': {'values': comments},
      });
      return provider.comments(id);
    }

    test('are about lines of either side, or the whole file', () async {
      final loaded = await load([
        comment(1, inline: inline(to: 9)),
        comment(2, inline: inline(from: 7)),
        // An unchanged line.
        comment(3, inline: inline(from: 7, to: 9)),
        comment(4, inline: inline(startTo: 5, to: 9)),
        comment(5, inline: inline(startFrom: 5, from: 9)),
        comment(6, inline: inline()),
      ]);
      expect(loaded.map((c) => c.place!.lines), [
        (side: FileSide.now, first: 9, last: 9),
        (side: FileSide.old, first: 7, last: 7),
        (side: FileSide.now, first: 9, last: 9),
        (side: FileSide.now, first: 5, last: 9),
        (side: FileSide.old, first: 5, last: 9),
        null,
      ]);
    });

    test('of a thread have one place', () async {
      final loaded = await load([
        comment(1, inline: {...inline(to: 9), 'outdated': true}),
        comment(2, parent: 1, inline: inline(to: 30)),
        comment(3, parent: 2),
      ]);
      expect(loaded.map((c) => c.place).toSet(), hasLength(1));
      expect(loaded.map((c) => c.isOutdated), [true, true, true]);
    });

    test('that are deleted stay only while they have answers', () async {
      final loaded = await load([
        comment(1, text: '', isDeleted: true),
        comment(2, text: '', isDeleted: true),
        comment(3, parent: 2, text: '', isDeleted: true),
        comment(4, parent: 3),
        comment(5),
        comment(6, parent: 5, text: '', isDeleted: true),
        comment(7, isPending: true),
      ]);
      expect(loaded.map((c) => c.id), ['2', '3', '4', '5']);
    });

    test('are resolved when Bitbucket says so', () async {
      final loaded = await load([
        comment(1),
        {...comment(2), 'resolution': null},
        {
          ...comment(3),
          'resolution': {'type': 'comment_resolution'},
        },
      ]);
      expect(loaded.map((c) => c.isResolved), [false, false, true]);
    });

    test('that could not be resolved say why', () async {
      site.instead = (request) => request.method == 'GET'
          ? http.Response(jsonEncode(comment(1)), 200)
          : http.Response('{}', 409);
      await expectLater(
        provider.setResolved(id, '1', isResolved: true),
        throwsGitFailure(GitFailure.conflict),
      );
    });

    test('show names instead of codes, and send the codes', () async {
      final loaded = await load([
        comment(
          1,
          text: '@{557057:ab} look',
          html:
              '<p><span class="ap-mention" data-atlassian-id="557057:ab">'
              '@Ann O&#39;Neil</span> look</p>',
        ),
      ]);
      expect(loaded.single.text, "@Ann O'Neil look");
      Object? sent;
      site.instead = (request) {
        sent = jsonDecode(request.body);
        return http.Response.bytes(utf8.encode(jsonEncode(comment(1))), 200);
      };
      await provider.editComment(id, '1', "@Ann O'Neil look here");
      expect(sent, {
        'content': {'raw': '@{557057:ab} look here'},
      });
    });
  });

  test('mentions are never sent to somebody else', () {
    String span(String code, String name) =>
        '<span class="ap-mention" data-atlassian-id="$code">@$name</span>';
    final mentions = Mentions()
      ..learn('${span('1', 'Ann')} ${span('2', 'Ann Lee')} ${span('3', 'Ann')}')
      ..learn(null);
    expect(mentions.toNames('@{1} @{2} @{3} @{4}'), '@Ann @Ann Lee @{3} @{4}');
    expect(
      mentions.toCodes('@Ann @Ann Lee, @Annabel @Annė a@Ann'),
      '@{1} @{2}, @Annabel @Annė a@{1}',
    );
  });

  test('mentions keep their code when the name is not clear', () {
    final mentions = Mentions()
      ..learn('<span data-atlassian-id="1">@Ann</span>')
      ..learn('<span data-atlassian-id="2">@Ann Lee</span>');
    expect(mentions.toNames('@{1} Lee'), '@{1} Lee');
    expect(mentions.toNames('@{1}s'), '@{1}s');
    expect(mentions.toNames('@{1}, Lee'), '@Ann, Lee');
  });

  test('a text that did not change is sent as it was', () {
    final mentions = Mentions()
      ..learn('<span data-atlassian-id="1">@Ann</span>');
    for (final text in ['Write `@Ann` here', 'Ask @{1}', '@{1} and `@Ann`']) {
      expect(mentions.toCodes(mentions.toNames(text)), text);
    }
  });

  group('a diff of many files', () {
    test('is split by path', () {
      const diff = r'''
diff --git a/one.ts b/one.ts
index 1..2 100644
--- a/one.ts
+++ b/one.ts
@@ -1,2 +1,2 @@
--- removed line
+diff --git a/x b/x
 
diff --git a/old name.ts b/new name.ts
similarity index 100%
rename from old name.ts
rename to new name.ts
diff --git a/gone.ts b/gone.ts
deleted file mode 100644
--- a/gone.ts
+++ /dev/null
@@ -1 +0,0 @@
-x
diff --git "a/\305\241 \"q\".ts" "b/\305\241 \"q\".ts"
--- "a/\305\241 \"q\".ts"
+++ "b/\305\241 \"q\".ts"
@@ -1 +1 @@
-x
+y
diff --git a/a b/logo.png b/a b/logo.png
index 3..4 100644
Binary files a/a b/logo.png and b/a b/logo.png differ
''';
      final files = splitDiff(diff);
      expect(files.keys, [
        'one.ts',
        'new name.ts',
        'gone.ts',
        'š "q".ts',
        'a b/logo.png',
      ]);
      expect(files.values.join(), diff);
      expect(splitDiff(''), isEmpty);
    });

    test('has a tab after a path with spaces', () {
      const diff =
          'diff --git a/a b.ts b/a b.ts\n--- a/a b.ts\t\n+++ b/a b.ts\t\n@@ ';
      expect(splitDiff(diff).keys, ['a b.ts']);
    });

    test('has fingerprints that follow the changes', () {
      String diff(String index, int line, String text) =>
          'diff --git a/a b/a\nindex $index\n--- a/a\n+++ b/a\n'
          '@@ -$line +$line @@\n-x\n+$text\n';
      final first = fingerprintOf(diff('1..2', 5, 'y'));
      expect(fingerprintOf(diff('3..4', 9, 'y')), first);
      expect(fingerprintOf(diff('1..2', 5, 'z')), isNot(first));
      String binary(String index) =>
          'diff --git a/a b/a\nindex $index\nBinary files a/a and b/a differ\n';
      expect(
        fingerprintOf(binary('1..2')),
        isNot(fingerprintOf(binary('1..3'))),
      );
    });
  });
}
