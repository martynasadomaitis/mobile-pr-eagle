import 'package:pr_eagle/git_providers/github/github_git_provider.dart';

import '../support/fake_github.dart';
import 'git_provider_tests.dart';

void main() {
  gitProviderTests(() {
    final site = FakeGitHub();
    return GitHubGitProvider(
      site.api,
      me: FakeGitHub.me,
      repositories: [
        for (final each in site.repositories)
          if (each.startsWith('acme-pay/')) each,
      ],
      mergeCheckDelay: Duration.zero,
    );
  });
}
