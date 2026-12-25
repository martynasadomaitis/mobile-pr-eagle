import 'package:flutter_test/flutter_test.dart';
import 'package:pr_eagle/core/diff.dart';
import 'package:pr_eagle/core/models.dart';
import 'package:pr_eagle/git_providers/git_provider.dart';

Matcher throwsGitFailure(GitFailure failure) =>
    throwsA(isA<GitException>().having((e) => e.failure, 'failure', failure));

/// What every [GitProvider] must do, so that the demo behaves like a real one.
void gitProviderTests(GitProvider Function() create) {
  test('lists open pull requests, newest first, by tab', () async {
    final provider = create();
    final [reviewing, mine, all] = await Future.wait(
      PullRequestTab.values.map(provider.pullRequests),
    );
    expect(reviewing, isNotEmpty);
    expect(
      reviewing.every((p) => p.reviewers.any((r) => r.person.isMe)),
      isTrue,
    );
    expect(mine, isNotEmpty);
    expect(mine.every((p) => p.author.isMe), isTrue);
    expect(
      all.map((p) => p.id),
      containsAll([...reviewing, ...mine].map((p) => p.id)),
    );
    for (final list in [reviewing, mine, all]) {
      expect(list.every((p) => p.state == PullRequestState.open), isTrue);
      for (var i = 1; i < list.length; i++) {
        expect(list[i].createdOn.isAfter(list[i - 1].createdOn), isFalse);
      }
    }
  });

  test('gives the details of every listed pull request', () async {
    final provider = create();
    for (final listed in await provider.pullRequests(PullRequestTab.all)) {
      final id = listed.id;
      final pullRequest = await provider.pullRequest(id);
      expect(pullRequest.title, listed.title);
      final files = await provider.changedFiles(pullRequest.revision);
      expect(await provider.lineCounts(id), totalLines(files));
      expect(files.map((f) => f.path).toSet(), hasLength(files.length));
      for (final file in files) {
        expect(file.oldPath != null, file.change == FileChange.renamed);
      }
      await provider.builds(id);
      await provider.hasConflicts(id);
    }
  });

  test('gives a diff and the content of every changed file', () async {
    final provider = create();
    for (final listed in await provider.pullRequests(PullRequestTab.all)) {
      final revision = (await provider.pullRequest(listed.id)).revision;
      for (final file in await provider.changedFiles(revision)) {
        final source = await provider.fileDiff(revision, file);
        final diff = FileDiff.parse(source);
        int count(LineKind kind) => diff.blocks
            .expand((block) => block.lines)
            .where((line) => line.kind == kind)
            .length;
        expect(
          (added: count(LineKind.added), removed: count(LineKind.removed)),
          file.lines,
          reason: file.path,
        );
        if (file.isBinary) continue;
        if (file.change == FileChange.deleted) {
          await expectLater(
            provider.fileContent(revision, file),
            throwsGitFailure(GitFailure.notFound),
          );
          continue;
        }
        final content = splitLines(await provider.fileContent(revision, file));
        expect(diff.leadsTo(content), isTrue, reason: file.path);
        if (file.change == FileChange.added) {
          expect(content, hasLength(file.lines.added));
        }
      }
    }
  });

  test('reports a pull request that does not exist', () {
    const id = (repository: 'acme-pay/nothing', number: 1);
    expect(create().pullRequest(id), throwsGitFailure(GitFailure.notFound));
  });
}
