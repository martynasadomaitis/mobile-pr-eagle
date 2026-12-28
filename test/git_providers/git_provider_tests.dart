import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:pr_eagle/core/conflicts.dart';
import 'package:pr_eagle/core/diff.dart';
import 'package:pr_eagle/core/models.dart';
import 'package:pr_eagle/git_providers/git_provider.dart';

Matcher throwsGitFailure(GitFailure failure) =>
    throwsA(isA<GitException>().having((e) => e.failure, 'failure', failure));

/// What every [GitProvider] must do, so that the demo behaves like a real one.
void gitProviderTests(GitProvider Function() create) {
  test('lists open pull requests, newest first, by tab', () async {
    final provider = create();
    final [reviewing, mine, drafts, all] = await Future.wait(
      PullRequestTab.values.map(provider.pullRequests),
    );
    expect(reviewing, isNotEmpty);
    expect(
      reviewing.every((p) => p.reviewers.any((r) => r.person.isMe)),
      isTrue,
    );
    expect(mine, isNotEmpty);
    expect(mine.every((p) => p.author.isMe), isTrue);
    expect(drafts, isNotEmpty);
    expect(
      drafts.map((p) => p.id),
      all.where((p) => p.isDraft).map((p) => p.id),
    );
    expect(
      all.map((p) => p.id),
      containsAll([...reviewing, ...mine].map((p) => p.id)),
    );
    for (final list in [reviewing, mine, drafts, all]) {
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
      await provider.mergeChecks(id);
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

  test('gives every version of a file, and its size', () async {
    final provider = create();
    final all = await provider.pullRequests(PullRequestTab.all);
    final id = all.firstWhere((each) => each.id.number == 1204).id;
    final revision = (await provider.pullRequest(id)).revision;
    final files = await provider.changedFiles(revision);
    var images = 0;
    // The rest is generated, and all alike.
    for (final file in files.where((f) => !f.path.contains('generated'))) {
      for (final side in FileSide.values) {
        if (!file.hasVersion(side)) {
          await expectLater(
            provider.fileBytes(revision, file, side),
            throwsGitFailure(GitFailure.notFound),
          );
          await expectLater(
            provider.fileSize(revision, file, side),
            throwsGitFailure(GitFailure.notFound),
          );
          continue;
        }
        final bytes = await provider.fileBytes(revision, file, side);
        expect(
          await provider.fileSize(revision, file, side),
          bytes.length,
          reason: file.path,
        );
        if (file.isPhoto) {
          images++;
          // Unlike text, these are not valid UTF-8.
          expect(bytes.take(4), [0x89, 0x50, 0x4E, 0x47]);
        }
      }
    }
    expect(images, 3);
    final arrow = files.firstWhere((file) => file.name == 'arrow.svg');
    expect(
      utf8.decode(await provider.fileBytes(revision, arrow, FileSide.old)),
      contains('<circle'),
    );
    final now = await provider.fileBytes(revision, arrow, FileSide.now);
    expect(utf8.decode(now), await provider.fileContent(revision, arrow));
  });

  test('gives any file of the repository, changed or not', () async {
    final provider = create();
    final all = await provider.pullRequests(PullRequestTab.all);
    Future<Revision> revisionOf(int number) async =>
        (await provider.pullRequest(
          all.firstWhere((p) => p.id.number == number).id,
        )).revision;

    final icons = await revisionOf(1204);
    final files = await provider.changedFiles(icons);
    for (final name in ['logo.png', 'trash.svg']) {
      final file = files.firstWhere((each) => each.name == name);
      for (final (side, path) in [
        (FileSide.old, file.oldPath ?? file.path),
        (FileSide.now, file.path),
      ]) {
        expect(
          await provider.repositoryFile(icons, path, side),
          await provider.fileBytes(icons, file, side),
        );
      }
    }
    // Before it was renamed, and after it was deleted.
    for (final (path, side) in [
      ('assets/icons/trash.svg', FileSide.old),
      ('assets/icons/bin.svg', FileSide.now),
      ('assets/images/old-banner.png', FileSide.now),
      ('no/such/file.png', FileSide.now),
      ('no/such/file.png', FileSide.old),
    ]) {
      await expectLater(
        provider.repositoryFile(icons, path, side),
        throwsGitFailure(GitFailure.notFound),
      );
    }

    final webhooks = await revisionOf(482);
    for (final side in FileSide.values) {
      final image = await provider.repositoryFile(
        webhooks,
        'docs/images/delivery.svg',
        side,
      );
      expect(utf8.decode(image), startsWith('<svg'));
    }
  });

  test('has comments that belong to files and to each other', () async {
    final provider = create();
    var count = 0;
    for (final listed in await provider.pullRequests(PullRequestTab.all)) {
      final comments = await provider.comments(listed.id);
      final revision = (await provider.pullRequest(listed.id)).revision;
      final paths = {
        for (final file in await provider.changedFiles(revision)) file.path,
      };
      expect(listed.commentCount, comments.where((c) => !c.isDeleted).length);
      final byId = <String, Comment>{};
      for (final comment in comments) {
        if (comment.replyTo case final parent?) {
          expect(byId[parent]!.place, comment.place);
        }
        if (comment.place case (:final path, :final lines)) {
          expect(paths, contains(path));
          if (lines != null) expect(lines.first, lessThanOrEqualTo(lines.last));
        }
        byId[comment.id] = comment;
      }
      count += comments.length;
    }
    expect(count, greaterThan(0));
  });

  /// An open pull request that somebody else wrote.
  Future<PullRequest> other(GitProvider provider) async =>
      (await provider.pullRequests(
        PullRequestTab.all,
      )).firstWhere((p) => !p.author.isMe && !p.isApprovedByMe);

  test('adds, answers, changes and deletes comments', () async {
    final provider = create();
    final PullRequest(:id, :commentCount, :revision) = await other(provider);
    final path = (await provider.changedFiles(revision)).first.path;
    final place = (path: path, lines: (side: FileSide.now, first: 1, last: 2));

    final first = await provider.addComment(
      id,
      'One',
      place: place,
      commit: revision.commit,
    );
    expect((first.text, first.place, first.author.isMe), ('One', place, true));
    final reply = await provider.addComment(id, 'Two', replyTo: first.id);
    expect((reply.replyTo, reply.place), (first.id, place));
    final general = await provider.addComment(id, 'Three');
    expect(general.place, isNull);
    expect((await provider.pullRequest(id)).commentCount, commentCount + 3);

    await provider.editComment(id, general.id, 'Three!');
    Future<Comment?> find(Comment comment) async => (await provider.comments(
      id,
    )).where((c) => c.id == comment.id).firstOrNull;
    expect((await find(general))!.text, 'Three!');

    await expectLater(
      provider.addComment(id, 'Late', place: place, commit: 'another'),
      throwsGitFailure(GitFailure.conflict),
    );
    // A comment with replies can stay, without its text.
    await provider.deleteComment(id, first.id);
    expect((await find(first))?.isDeleted, isNot(isFalse));
    expect((await find(reply))!.isDeleted, isFalse);
    await provider.deleteComment(id, general.id);
    expect(await find(general), isNull);
    expect((await provider.pullRequest(id)).commentCount, commentCount + 1);
    await expectLater(
      provider.deleteComment(id, general.id),
      throwsGitFailure(GitFailure.notFound),
    );
  });

  test('resolves threads and opens them again', () async {
    final provider = create();
    final PullRequest(:id, :revision) = await other(provider);
    final path = (await provider.changedFiles(revision)).first.path;
    final first = await provider.addComment(
      id,
      'One',
      place: (path: path, lines: null),
    );
    expect(first.canBeAnswered, isTrue);
    final reply = await provider.addComment(id, 'Two', replyTo: first.id);
    expect(first.isResolved, isFalse);
    Future<Map<String, bool>> resolved() async => {
      for (final each in await provider.comments(id))
        if (each.id == first.id || each.id == reply.id)
          each.id: each.isResolved,
    };
    for (final isResolved in [true, false]) {
      await provider.setResolved(id, first.id, isResolved: isResolved);
      expect(await resolved(), {first.id: isResolved, reply.id: false});
      // Somebody else can have done it before.
      await provider.setResolved(id, first.id, isResolved: isResolved);
      expect(await resolved(), {first.id: isResolved, reply.id: false});
    }
    // Changing its text leaves it resolved.
    await provider.setResolved(id, first.id, isResolved: true);
    expect((await provider.editComment(id, first.id, '1')).isResolved, isTrue);
  });

  test("does not change somebody else's comment", () async {
    final provider = create();
    for (final PullRequest(:id) in await provider.pullRequests(
      PullRequestTab.all,
    )) {
      final comment = (await provider.comments(
        id,
      )).where((c) => !c.author.isMe && !c.isDeleted).firstOrNull;
      if (comment == null) continue;
      await expectLater(
        provider.editComment(id, comment.id, 'Mine now'),
        throwsGitFailure(GitFailure.noPermission),
      );
      return;
    }
    fail('Nobody else has commented');
  });

  test('approves and takes the approval back', () async {
    final provider = create();
    for (final PullRequest(:id, :approvals, :reviewers)
        in (await provider.pullRequests(
          PullRequestTab.all,
        )).where((p) => !p.isApprovedByMe)) {
      final wasAsked = reviewers.any((r) => r.person.isMe);
      await provider.setApproved(id, isApproved: true);
      final approved = await provider.pullRequest(id);
      expect(approved.isApprovedByMe, isTrue);
      expect(approved.approvals, approvals + 1);
      final reviewing = await provider.pullRequests(PullRequestTab.reviewing);
      expect(reviewing.any((p) => p.id == id), wasAsked);

      await provider.setApproved(id, isApproved: false);
      final after = await provider.pullRequest(id);
      expect(after.approvals, approvals);
      expect(after.reviewers, hasLength(reviewers.length));
    }
  });

  test('a declined pull request is closed', () async {
    final provider = create();
    final PullRequest(:id) = await other(provider);
    await provider.decline(id);
    expect((await provider.pullRequest(id)).state, PullRequestState.declined);
    final open = await provider.pullRequests(PullRequestTab.all);
    expect(open.map((p) => p.id), isNot(contains(id)));
    await expectLater(
      provider.setApproved(id, isApproved: true),
      throwsGitFailure(GitFailure.refused),
    );
  });

  test('tells which files have conflicts', () async {
    final provider = create();
    var withConflicts = 0;
    for (final listed in await provider.pullRequests(PullRequestTab.all)) {
      final checks = await provider.mergeChecks(listed.id);
      final conflicts = await provider.conflictingFiles(listed.id);
      expect(conflicts.isNotEmpty, checks.hasConflicts);
      if (conflicts.isEmpty) continue;
      withConflicts++;
      final known = {
        for (final file in await provider.changedFiles(listed.revision)) ...{
          file.path,
          ?file.oldPath,
        },
      };
      expect(known, containsAll(conflicts));
    }
    expect(withConflicts, greaterThan(0));
  });

  test('tells what the destination branch changed in a file', () async {
    final provider = create();
    final all = await provider.pullRequests(PullRequestTab.all);
    final id = all.firstWhere((each) => each.id.number == 1204).id;
    final revision = (await provider.pullRequest(id)).revision;
    final files = await provider.changedFiles(revision);
    Future<FileConflicts> conflictsIn(String name) async {
      final file = files.firstWhere((each) => each.name == name);
      return findConflicts(
        FileDiff.parse(await provider.fileDiff(revision, file)),
        FileDiff.parse(await provider.destinationDiff(revision, file)),
      );
    }

    final renamed = await conflictsIn('Icon.tsx');
    expect(renamed.all, hasLength(2));
    expect(renamed.all.first.others.join(), contains('tries'));
    expect((await conflictsIn('names.min.json')).all, hasLength(1));
    expect((await conflictsIn('Icon12.tsx')).isDeletedThere, isTrue);
    expect((await conflictsIn('arrow.svg')).all, isEmpty);
  });

  test('merges what is ready, and tells why it does not merge', () async {
    final provider = create();
    var merged = 0, refused = 0;
    for (final listed in await provider.pullRequests(PullRequestTab.all)) {
      expect(listed.mergeStrategies, isNotEmpty);
      final checks = await provider.mergeChecks(listed.id);
      Object? error;
      try {
        await provider.merge(listed.id, (
          strategy: listed.mergeStrategies.first,
          message: 'Merge it',
          deletesSourceBranch: false,
        ));
      } on GitException catch (refusal) {
        error = refusal;
        expect(refusal.failure, GitFailure.refused);
        expect(refusal.reason, isNotEmpty);
      }
      if (checks.hasConflicts! || listed.isDraft) expect(error, isNotNull);
      error == null ? merged++ : refused++;
      expect(
        (await provider.pullRequest(listed.id)).state,
        error == null ? PullRequestState.merged : PullRequestState.open,
      );
    }
    expect((merged > 0, refused > 0), (true, true));
  });

  test('changes the title and description, and nothing else', () async {
    final provider = create();
    final [draft, ...] = await provider.pullRequests(PullRequestTab.drafts);
    for (final before in [await other(provider), draft]) {
      await provider.editPullRequest(
        before.id,
        title: 'Another title',
        description: '',
      );
      final after = await provider.pullRequest(before.id);
      expect((after.title, after.description), ('Another title', ''));
      expect(after.reviewers.length, before.reviewers.length);
      expect(after.destinationBranch, before.destinationBranch);
      expect(after.isDraft, before.isDraft);
    }
  });

  test('turns one into a draft and back, and changes nothing else', () async {
    final provider = create();
    // The list can lack the description.
    final before = (await Future.wait([
      for (final each in await provider.pullRequests(PullRequestTab.all))
        provider.pullRequest(each.id),
    ])).firstWhere((p) => p.approvals > 0 && p.description.isNotEmpty);
    Future<bool> isListed() async => (await provider.pullRequests(
      PullRequestTab.drafts,
    )).any((p) => p.id == before.id);

    for (final isDraft in [true, false]) {
      await provider.setDraft(before.id, isDraft: isDraft);
      final after = await provider.pullRequest(before.id);
      expect(after.isDraft, isDraft);
      expect(await isListed(), isDraft);
      expect(after.title, before.title);
      expect(after.description, before.description);
      expect(after.approvals, before.approvals);
      expect(after.reviewers, hasLength(before.reviewers.length));
      expect(after.deletesSourceBranch, before.deletesSourceBranch);
    }

    await provider.decline(before.id);
    await expectLater(
      provider.setDraft(before.id, isDraft: true),
      throwsGitFailure(GitFailure.refused),
    );
  });

  test('reports a pull request that does not exist', () {
    const id = (repository: 'acme-pay/nothing', number: 1);
    expect(create().pullRequest(id), throwsGitFailure(GitFailure.notFound));
  });
}
