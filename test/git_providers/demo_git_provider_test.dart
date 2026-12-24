import 'package:flutter_test/flutter_test.dart';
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

  test('can have no pull requests', () async {
    final provider = DemoGitProvider()..isEmpty = true;
    expect(await provider.pullRequests(PullRequestTab.all), isEmpty);
  });
}
