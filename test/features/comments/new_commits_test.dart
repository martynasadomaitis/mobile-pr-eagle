import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pr_eagle/core/models.dart';
import 'package:pr_eagle/features/comments/comments.dart';
import 'package:pr_eagle/git_providers/demo/demo_git_provider.dart';
import 'package:pr_eagle/git_providers/git_provider.dart';
import 'package:pr_eagle/git_providers/providers.dart';

/// Acts as if the author pushed a commit after the user opened a pull request.
class _PushedProvider extends DemoGitProvider {
  int loads = 0;
  final commits = <String?>[];

  @override
  Future<PullRequest> pullRequest(PullRequestId id) {
    loads++;
    return super.pullRequest(id);
  }

  @override
  Future<Comment> addComment(
    PullRequestId id,
    String text, {
    CommentPlace? place,
    String? commit,
    String? replyTo,
  }) async {
    commits.add(commit);
    throw newCommits;
  }
}

void main() {
  test('a comment on an old commit is kept, and the new one loads', () async {
    const id = (repository: 'acme-pay/billing-api', number: 482);
    final provider = _PushedProvider();
    final container = ProviderContainer.test(
      retry: neverRetry,
      overrides: [gitProviderProvider.overrideWithValue(provider)],
    )..listen(pullRequestProvider(id), (_, _) {});
    final shown = await container.read(pullRequestProvider(id).future);

    container
        .read(pendingCommentsProvider(id).notifier)
        .add(
          'Why?',
          place: (path: 'a.ts', lines: (side: FileSide.now, first: 1, last: 1)),
        );
    await pumpEventQueue();
    final [pending] = container
        .read(pendingCommentsProvider(id))
        .values
        .toList();
    expect((pending.comment.text, pending.error), ('Why?', newCommits));
    expect(provider.commits, [shown.commit]);
    expect(provider.loads, 2);
  });
}
