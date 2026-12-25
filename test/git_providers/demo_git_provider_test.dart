import 'package:flutter_test/flutter_test.dart';
import 'package:pr_eagle/core/models.dart';
import 'package:pr_eagle/git_providers/demo/demo_git_provider.dart';
import 'package:pr_eagle/git_providers/git_provider.dart';

import 'git_provider_tests.dart';

void main() {
  gitProviderTests(DemoGitProvider.new);

  test('fails only the next request', () async {
    final provider = DemoGitProvider()..nextFailure = GitFailure.offline;
    final first = provider.pullRequests(PullRequestTab.all);
    final second = provider.pullRequests(PullRequestTab.mine);
    await expectLater(first, throwsGitFailure(GitFailure.offline));
    expect(await second, isNotEmpty);
  });

  group('merge queue', () {
    const id = (repository: 'acme-pay/billing-api', number: 482);
    late DemoGitProvider provider;

    Future<void> queue(Duration time) async {
      provider = DemoGitProvider()
        ..hasMergeQueue = true
        ..queueTime = time;
      await provider.setApproved(id, isApproved: true);
      final result = await provider.merge(id, (
        strategy: MergeStrategy.squash,
        message: null,
        deletesSourceBranch: true,
      ));
      expect(result, MergeResult.queued);
    }

    Future<PullRequestState> state() async =>
        (await provider.pullRequest(id)).state;

    const time = Duration(milliseconds: 20);
    Future<void> wait() => Future.delayed(time * 2);

    test('merges after a while', () async {
      await queue(time);
      expect(await state(), PullRequestState.open);
      await wait();
      final open = await provider.pullRequests(PullRequestTab.all);
      expect(open.map((each) => each.id), isNot(contains(id)));
      expect(await state(), PullRequestState.merged);
    });

    test('lets go of one that was declined, or lost its approval', () async {
      await queue(time);
      await provider.decline(id);
      await wait();
      expect(await state(), PullRequestState.declined);

      await queue(time);
      await provider.setApproved(id, isApproved: false);
      await wait();
      expect(await state(), PullRequestState.open);
    });

    test('cannot be left when the time is over', () async {
      await queue(time);
      await wait();
      await expectLater(
        provider.decline(id),
        throwsGitFailure(GitFailure.refused),
      );
      expect(await state(), PullRequestState.merged);
    });
  });

  test('can have no pull requests', () async {
    final provider = DemoGitProvider()..isEmpty = true;
    expect(await provider.pullRequests(PullRequestTab.all), isEmpty);
  });
}
