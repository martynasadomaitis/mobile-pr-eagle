import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/diff.dart';
import '../core/highlight/highlighter.dart';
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

/// The files at the commit that [pullRequestProvider] has, so that nobody
/// marks a version as reviewed that the viewer did not show. Refresh that one to
/// load these again.
final changedFilesProvider = FutureProvider.autoDispose
    .family<List<ChangedFile>, PullRequestId>((ref, id) async {
      final provider = ref.watch(gitProviderProvider);
      final pullRequest = await ref.watch(pullRequestProvider(id).future);
      return provider.changedFiles(pullRequest.revision);
    });

/// A changed file at one commit of a pull request.
typedef FileVersion = ({Revision revision, ChangedFile file});

/// Kept once loaded, so that going back to a file needs no request.
final fileDiffProvider = FutureProvider.autoDispose
    .family<FileDiff, FileVersion>((ref, version) async {
      final (:revision, :file) = version;
      final diff = FileDiff.parse(
        await ref.watch(gitProviderProvider).fileDiff(revision, file),
      );
      if (ref.mounted) ref.keepAlive();
      return diff;
    });

/// The lines of the changed file. Fails when they do not fit the diff, which
/// happens when the pull request changes between the two requests.
final fileContentProvider = FutureProvider.autoDispose
    .family<List<String>, FileVersion>((ref, version) async {
      final (:revision, :file) = version;
      final loadingDiff = ref.watch(fileDiffProvider(version).future)..ignore();
      final content = splitLines(
        await ref.watch(gitProviderProvider).fileContent(revision, file),
      );
      if (!(await loadingDiff).leadsTo(content)) {
        throw const GitException(GitFailure.conflict);
      }
      if (ref.mounted) ref.keepAlive();
      return content;
    });

/// Finds the colours of a file. Tests replace it, because they cannot wait for
/// work in the background.
final highlightProvider = Provider((_) => highlightInBackground);

/// The colours of the changed file by line, or null when it has none.
final fileColorsProvider = FutureProvider.autoDispose
    .family<List<List<HighlightToken>>?, FileVersion>((ref, version) async {
      final language = languageForPath(version.file.path);
      if (language == null) return null;
      final highlight = ref.watch(highlightProvider);
      final content = await ref.watch(fileContentProvider(version).future);
      final code = content.join('\n');
      if (code.length > _longestColored) return null;
      return highlight(code, language);
    });

/// In characters. Colours for a longer file would take too long.
const _longestColored = 1000000;
