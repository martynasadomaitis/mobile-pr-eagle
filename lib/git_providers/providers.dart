import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/conflicts.dart';
import '../core/diff.dart';
import '../core/highlight/highlighter.dart';
import '../core/models.dart';
import 'bitbucket/bitbucket_git_provider.dart';
import 'demo/demo_git_provider.dart';
import 'git_provider.dart';
import 'session.dart';

/// The Git site in use. While nobody is signed in, its requests fail.
final gitProviderProvider = Provider<GitProvider>((ref) {
  if (ref.watch(sessionProvider.select((session) => session.isDemo))) {
    return DemoGitProvider(delay: const Duration(milliseconds: 400));
  }
  final (me, repositories) = ref.watch(
    sessionProvider.select(
      (session) => (
        session.account?.personId ?? '',
        session.account?.repositories ?? const <String>[],
      ),
    ),
  );
  return BitbucketGitProvider(
    ref.watch(bitbucketApiProvider),
    me: me,
    repositories: repositories,
  );
});

/// Riverpod would retry failed requests by itself. That hides errors and uses
/// up the request limit, so the user decides when to try again.
Duration? neverRetry(int retryCount, Object error) => null;

extension LoadedValue<T> on AsyncValue<T> {
  bool get hasFailed => hasError && !isLoading;

  /// The value, unless loading it again failed. An old value must then not look
  /// current.
  T? get current => hasFailed ? null : value;
}

/// The list of one Git site and user. After changing either, an old value must
/// not show while loading, or when that fails.
typedef PullRequestList = ({GitProvider from, PullRequestTab tab});

/// Something [of] a pull request, for the same reason also from one Git site and
/// user. Those of the old list also do not load again for the new user.
typedef Detail<T> = ({GitProvider from, T of});

final pullRequestsProvider =
    FutureProvider.family<List<PullRequest>, PullRequestList>(
      (_, list) => list.from.pullRequests(list.tab),
    );

final pullRequestProvider = FutureProvider.autoDispose
    .family<PullRequest, PullRequestId>((ref, id) async {
      final from = ref.watch(gitProviderProvider);
      final loaded = await from.pullRequest(id);
      // The list may have loaded these a while ago.
      if (ref.mounted) {
        ref
          ..invalidate(buildsProvider((from: from, of: loaded.revision)))
          ..invalidate(mergeChecksProvider((from: from, of: id)));
      }
      return loaded;
    });

final lineCountsProvider = FutureProvider.family<LineCounts, Detail<Revision>>(
  (_, detail) => detail.from.lineCounts(detail.of.id),
);

/// Builds can still change for a commit. They load again on refreshing, and
/// when a pull request is opened.
final buildsProvider =
    FutureProvider.family<List<BuildResult>, Detail<Revision>>(
      (_, detail) => detail.from.builds(detail.of.id),
    );

/// Load again together with the builds.
final mergeChecksProvider =
    FutureProvider.family<MergeChecks, Detail<PullRequestId>>(
      (_, detail) => detail.from.mergeChecks(detail.of),
    );

/// The paths of the files with merge conflicts. Asks for them only when there
/// are any.
final conflictingFilesProvider = FutureProvider.autoDispose
    .family<Set<String>, PullRequestId>((ref, id) async {
      final provider = ref.watch(gitProviderProvider);
      final pullRequest = await ref.watch(pullRequestProvider(id).future);
      if (!ref.mounted || pullRequest.state != PullRequestState.open) {
        return const {};
      }
      final checks = await ref.watch(
        mergeChecksProvider((from: provider, of: id)).future,
      );
      return checks.hasConflicts ?? false
          ? provider.conflictingFiles(id)
          : const {};
    });

/// Where a file with merge conflicts has them.
final fileConflictsProvider = FutureProvider.autoDispose
    .family<FileConflicts, FileVersion>((ref, version) async {
      final (:revision, :file) = version;
      final ours = ref.watch(fileDiffProvider(version).future)..ignore();
      final theirs = await ref
          .watch(gitProviderProvider)
          .destinationDiff(revision, file);
      return findConflicts(await ours, FileDiff.parse(theirs));
    });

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
