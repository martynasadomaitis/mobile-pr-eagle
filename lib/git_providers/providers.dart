import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/models.dart';
import 'demo/demo_git_provider.dart';
import 'git_provider.dart';

/// The Git site in use. Always the demo until Bitbucket is added (plan step 6).
final gitProviderProvider = Provider<GitProvider>(
  (ref) => DemoGitProvider(delay: const Duration(milliseconds: 400)),
);

/// Riverpod would retry failed requests by itself. That hides errors and uses
/// up the request limit, so the user decides when to try again.
Duration? neverRetry(int retryCount, Object error) => null;

extension LoadedValue<T> on AsyncValue<T> {
  bool get hasFailed => hasError && !isLoading;

  /// The value, unless loading it again failed. An old value must then not look
  /// current.
  T? get current => hasFailed ? null : value;
}

/// A pull request at one commit. Data that belongs to a commit stays valid
/// until there is a new one.
typedef Revision = ({PullRequestId id, String commit});

extension PullRequestRevision on PullRequest {
  Revision get revision => (id: id, commit: commit);
}

final pullRequestsProvider =
    FutureProvider.family<List<PullRequest>, PullRequestTab>(
      (ref, tab) => ref.watch(gitProviderProvider).pullRequests(tab),
    );

final pullRequestProvider = FutureProvider.autoDispose
    .family<PullRequest, PullRequestId>((ref, id) async {
      final loaded = await ref.watch(gitProviderProvider).pullRequest(id);
      // The list may have loaded these a while ago.
      if (ref.mounted) {
        ref
          ..invalidate(buildsProvider(loaded.revision))
          ..invalidate(hasConflictsProvider(id));
      }
      return loaded;
    });

final lineCountsProvider = FutureProvider.family<LineCounts, Revision>(
  (ref, revision) => ref.watch(gitProviderProvider).lineCounts(revision.id),
);

/// Builds can still change for a commit. They load again on refreshing, and
/// when a pull request is opened.
final buildsProvider = FutureProvider.family<List<BuildResult>, Revision>(
  (ref, revision) => ref.watch(gitProviderProvider).builds(revision.id),
);

final hasConflictsProvider = FutureProvider.autoDispose
    .family<bool, PullRequestId>(
      (ref, id) => ref.watch(gitProviderProvider).hasConflicts(id),
    );

final changedFilesProvider = FutureProvider.autoDispose
    .family<List<ChangedFile>, PullRequestId>(
      (ref, id) => ref.watch(gitProviderProvider).changedFiles(id),
    );
