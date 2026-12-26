import 'package:pr_eagle/git_providers/bitbucket/bitbucket_git_provider.dart';

import '../support/fake_bitbucket.dart';
import 'git_provider_tests.dart';

void main() {
  gitProviderTests(() {
    final site = FakeBitbucket();
    return BitbucketGitProvider(
      site.api,
      me: FakeBitbucket.me,
      repositories: [
        for (final name in site.repositories['acme-pay']!) 'acme-pay/$name',
      ],
      mergeCheckDelay: Duration.zero,
    );
  });
}
