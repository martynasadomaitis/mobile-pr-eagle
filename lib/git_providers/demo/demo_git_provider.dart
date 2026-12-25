import '../../core/models.dart';
import '../git_provider.dart';
import 'demo_data.dart';
import 'demo_files.dart';

/// Made-up pull requests, kept in memory. Never uses the network.
class DemoGitProvider implements GitProvider {
  DemoGitProvider({this.delay = Duration.zero, DateTime? now})
    : _data = buildDemoData(now ?? DateTime.now());

  final List<DemoPullRequest> _data;

  /// How long every request takes.
  Duration delay;

  /// Makes the next request fail, once.
  GitFailure? nextFailure;

  /// Acts like a workspace without open pull requests.
  bool isEmpty = false;

  @override
  String get workspaceLabel => 'Demo data / $demoWorkspace';

  @override
  Future<List<PullRequest>> pullRequests(PullRequestTab tab) => _respond(() {
    if (isEmpty) return [];
    return [
      for (final DemoPullRequest(:pullRequest) in _data)
        if (switch (tab) {
          PullRequestTab.reviewing => pullRequest.reviewers.any(
            (r) => r.person.isMe,
          ),
          PullRequestTab.mine => pullRequest.author.isMe,
          PullRequestTab.all => true,
        })
          pullRequest,
    ]..sort((a, b) => b.createdOn.compareTo(a.createdOn));
  });

  @override
  Future<PullRequest> pullRequest(PullRequestId id) =>
      _respond(() => _find(id).pullRequest);

  @override
  Future<LineCounts> lineCounts(PullRequestId id) =>
      _respond(() => totalLines(_changedFiles(id)));

  @override
  Future<List<BuildResult>> builds(PullRequestId id) =>
      _respond(() => _find(id).builds);

  @override
  Future<bool> hasConflicts(PullRequestId id) =>
      _respond(() => _find(id).hasConflicts);

  @override
  Future<List<ChangedFile>> changedFiles(Revision revision) =>
      _respond(() => _changedFiles(revision.id));

  @override
  Future<String> fileDiff(Revision revision, ChangedFile file) =>
      _respond(() => _findFile(revision.id, file).diff());

  @override
  Future<String> fileContent(Revision revision, ChangedFile file) =>
      _respond(() {
        if (file.change == FileChange.deleted) {
          throw const GitException(GitFailure.notFound);
        }
        return _findFile(revision.id, file).content;
      });

  List<ChangedFile> _changedFiles(PullRequestId id) => [
    for (final demo in _find(id).files) demo.file,
  ];

  DemoFile _findFile(PullRequestId id, ChangedFile file) =>
      _find(id).files.firstWhere(
        (demo) => demo.file.path == file.path,
        orElse: () => throw const GitException(GitFailure.notFound),
      );

  DemoPullRequest _find(PullRequestId id) => _data.firstWhere(
    (demo) => demo.pullRequest.id == id,
    orElse: () => throw const GitException(GitFailure.notFound),
  );

  Future<T> _respond<T>(T Function() answer) async {
    final failure = nextFailure;
    nextFailure = null;
    if (delay > Duration.zero) await Future<void>.delayed(delay);
    if (failure != null) throw GitException(failure);
    return answer();
  }
}
