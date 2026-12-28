import 'dart:math' as math;

import '../../core/models.dart';
import '../diff_files.dart';
import '../site_api.dart';

/// Turns the answers of GitHub into the models of the app. [me] is the id of
/// the signed-in user, made by [personId].
class GitHubMapping {
  const GitHubMapping({required this.me});

  final String me;

  /// GitHub's numbers alone could be those of an account of another site.
  static String personId(int number) => 'github:$number';

  /// Null stands for somebody whose account was deleted.
  Person person(Json? user) {
    final login = user?['login'] as String?;
    final id = switch (user?['databaseId']) {
      final int number => personId(number),
      _ => login ?? '',
    };
    return Person(
      id: id,
      name: switch (user?['name']) {
        final String name when name.trim().isNotEmpty => name.trim(),
        _ => login ?? 'Former user',
      },
      isMe: id == me,
    );
  }

  static List<Json> nodesOf(Object? connection) => [
    for (final node in (connection as Json?)?['nodes'] as List? ?? const [])
      ?node as Json?,
  ];

  /// Web pages send Windows line breaks.
  static String textOf(Object? body) =>
      (body as String? ?? '').replaceAll('\r\n', '\n');

  /// The people and teams that were asked. Null stands for a team that the
  /// token may not know the name of.
  Iterable<Person?> _asked(Object? connection) =>
      nodesOf(connection).map((node) {
        final reviewer = node['requestedReviewer'] as Json?;
        return switch (reviewer?['combinedSlug']) {
          final String team => Person(id: _team + team, name: team),
          _ when reviewer?['login'] == null => null,
          _ => person(reviewer),
        };
      });

  static const _team = 'team:';
  static bool _isTeam(Person? person) => person?.id.startsWith(_team) ?? true;

  /// Whether a team still has to review it, which the user may be in.
  bool waitsForTeam(Json json) => _asked(json['reviewRequests']).any(_isTeam);

  /// [isAskedAsTeam] tells that the user is in a team that has to review it.
  PullRequest pullRequest(
    String repository,
    Json json, {
    bool isAskedAsTeam = false,
  }) {
    final author = person(json['author'] as Json?);
    // GitHub forgets who was asked as soon as they have reviewed. Whoever
    // reviews can do it for a team that was asked.
    final everAsked = _asked(json['timelineItems']).toList();
    final askedTeam = everAsked.any(_isTeam);
    bool wasAsked(Person person) =>
        askedTeam || everAsked.any((each) => each?.id == person.id);
    final reviewed = [
      for (final review in nodesOf(json['latestOpinionatedReviews']))
        (
          person: person(review['author'] as Json?),
          state: switch (review['state']) {
            'APPROVED' => ReviewState.approved,
            'CHANGES_REQUESTED' => ReviewState.changesRequested,
            // An approval that was taken back.
            _ => ReviewState.notReviewed,
          },
        ),
    ];
    // A comment in a file is a review too, but says nothing about approving.
    final commented = {
      for (final review in nodesOf(json['latestReviews']))
        if (person(review['author'] as Json?) case final it
            when it.id != author.id &&
                !reviewed.any((each) => each.person.id == it.id) &&
                (it.isMe && askedTeam ||
                    everAsked.any((each) => each?.id == it.id)))
          it.id: it,
    };
    final waiting = {
      // Somebody else can have to review it for the same team.
      if (isAskedAsTeam && !reviewed.any((each) => each.person.isMe))
        me: Person(id: me, name: 'You', isMe: true),
      for (final each in _asked(json['reviewRequests']).nonNulls) each.id: each,
    };
    final settings = json['repository'] as Json;
    final branch = json['headRefName'] as String;
    // GitHub does not do this for forks.
    final deletesBranch =
        settings['deleteBranchOnMerge'] == true &&
        json['isCrossRepository'] != true;
    final owner = (json['headRepositoryOwner'] as Json?)?['login'] as String?;
    return PullRequest(
      id: (repository: repository, number: json['number'] as int),
      title: json['title'] as String,
      description: textOf(json['body']),
      author: author,
      createdOn: DateTime.parse(json['createdAt'] as String),
      state: switch (json['state']) {
        'OPEN' => PullRequestState.open,
        'MERGED' => PullRequestState.merged,
        _ => PullRequestState.declined,
      },
      isDraft: json['isDraft'] as bool,
      sourceBranch: json['isCrossRepository'] == true && owner != null
          ? '$owner:$branch'
          : branch,
      destinationBranch: json['baseRefName'] as String,
      commit: json['headRefOid'] as String,
      reviewers: [
        // Also those who were asked again after a review.
        ...waiting.values.map(Reviewer.new),
        for (final (:person, :state) in reviewed)
          if (!waiting.containsKey(person.id) &&
              (wasAsked(person) || state != ReviewState.notReviewed))
            Reviewer(person, state, wasAsked(person)),
        for (final person in commented.values)
          if (!waiting.containsKey(person.id)) Reviewer(person),
      ],
      commentCount: json['totalCommentsCount'] as int? ?? 0,
      mergeStrategies: _mergeStrategies(settings),
      deletesSourceBranch: deletesBranch,
      mustDeleteSourceBranch: deletesBranch,
      canBeApproved: !author.isMe,
    );
  }

  static List<MergeStrategy> _mergeStrategies(Json settings) {
    final allowed = {
      if (settings['mergeCommitAllowed'] == true) MergeStrategy.mergeCommit,
      if (settings['squashMergeAllowed'] == true) MergeStrategy.squash,
      if (settings['rebaseMergeAllowed'] == true)
        MergeStrategy.rebaseFastForward,
    };
    final first = switch (settings['viewerDefaultMergeMethod']) {
      'SQUASH' => MergeStrategy.squash,
      'REBASE' => MergeStrategy.rebaseFastForward,
      _ => MergeStrategy.mergeCommit,
    };
    return allowed.isEmpty
        ? const [MergeStrategy.mergeCommit]
        : [
            if (allowed.contains(first)) first,
            ...allowed.where((each) => each != first),
          ];
  }

  /// How GitHub calls a strategy that [_mergeStrategies] gave.
  static String mergeMethod(MergeStrategy strategy) => switch (strategy) {
    MergeStrategy.squash => 'squash',
    MergeStrategy.rebaseFastForward => 'rebase',
    _ => 'merge',
  };

  static MergeChecks mergeChecks(Json json) {
    final branch = json['baseRef'] as Json?;
    final counts = [
      (branch?['refUpdateRule'] as Json?)?['requiredApprovingReviewCount'],
      for (final rule in nodesOf(branch?['rules']))
        (rule['parameters'] as Json?)?['requiredApprovingReviewCount'],
    ].whereType<int>();
    final waitsForReview = json['reviewDecision'] == 'REVIEW_REQUIRED';
    final needed = counts.isNotEmpty
        ? counts.reduce(math.max)
        : waitsForReview
        ? null
        : 0;
    final approvals = nodesOf(
      json['latestOpinionatedReviews'],
    ).where((each) => each['state'] == 'APPROVED').length;
    return (
      approvalsNeeded: needed,
      hasConflicts: switch (json['mergeable']) {
        'MERGEABLE' => false,
        'CONFLICTING' => true,
        _ => null,
      },
      isBlocked: switch (json['mergeStateStatus']) {
        'BEHIND' => true,
        // Too few approvals block it too, and show on their own.
        'BLOCKED' => !waitsForReview || needed == null || approvals >= needed,
        _ => false,
      },
    );
  }

  /// Null for a check that did not have to run.
  static BuildResult? build(Json json) {
    if (json['__typename'] == 'StatusContext') {
      return BuildResult(json['context'] as String, switch (json['state']) {
        'SUCCESS' => BuildState.passed,
        'FAILURE' || 'ERROR' => BuildState.failed,
        _ => BuildState.running,
      });
    }
    final state = switch (json['conclusion']) {
      _ when json['status'] != 'COMPLETED' => BuildState.running,
      'SKIPPED' => null,
      'SUCCESS' || 'NEUTRAL' => BuildState.passed,
      'CANCELLED' || 'STALE' => BuildState.stopped,
      _ => BuildState.failed,
    };
    return state == null ? null : BuildResult(json['name'] as String, state);
  }

  /// The id of an empty file. GitHub gives no diff for it, as for binary ones.
  static const _empty = 'e69de29bb2d1d6434b8b29ae775ad8c2e48c5391';

  static ChangedFile changedFile(Json json) {
    final path = json['filename'] as String;
    final patch = json['patch'] as String?;
    final change = switch (json['status']) {
      'added' || 'copied' => FileChange.added,
      'removed' => FileChange.deleted,
      'renamed' => FileChange.renamed,
      _ => FileChange.modified,
    };
    return ChangedFile(
      path: path,
      oldPath: change == FileChange.renamed ? oldPathOf(json) : null,
      change: change,
      fingerprint: patch == null
          ? 'content ${json['sha']}'
          : fingerprintOf(patch),
      lines: (
        added: json['additions'] as int,
        removed: json['deletions'] as int,
      ),
      isBinary:
          patch == null &&
          json['changes'] == 0 &&
          const {'added', 'removed', 'modified'}.contains(json['status']) &&
          json['sha'] != _empty,
    );
  }

  /// Null for a new file.
  static String? oldPathOf(Json json) => switch (json['status']) {
    'added' || 'copied' => null,
    _ => json['previous_filename'] as String? ?? json['filename'] as String,
  };

  /// What changed in a file, in Git's unified format. Null when GitHub left it
  /// out because it is too large.
  static String? diffOf(Json json) {
    final file = changedFile(json);
    if (file.isBinary) return 'Binary files differ';
    final patch = json['patch'] as String?;
    if (patch == null) return json['changes'] == 0 ? '' : null;
    final old = oldPathOf(json);
    return [
      old == null ? '--- /dev/null' : '--- a/$old',
      file.change == FileChange.deleted
          ? '+++ /dev/null'
          : '+++ b/${file.path}',
      patch,
      '',
    ].join('\n');
  }

  /// A comment on the pull request, or the text of a review. GitHub has no
  /// answers to these.
  Comment comment(Json json, {required String id, bool canBeDeleted = true}) =>
      Comment(
        id: id,
        author: person(json['author'] as Json?),
        createdOn: _timeOf(json),
        text: textOf(json['body']),
        canBeAnswered: false,
        canBeDeleted: canBeDeleted,
      );

  /// When others could first see it. A review can be started days before it is
  /// submitted.
  static DateTime _timeOf(Json json) => DateTime.parse(
    (json['submittedAt'] ?? json['publishedAt'] ?? json['createdAt']) as String,
  );

  /// A thread in a file. [comments] are all of its comments, oldest first.
  /// Leaves out the user's own ones that are not published yet.
  List<Comment> thread(Json json, List<Json> comments) {
    final published = [
      for (final each in comments)
        if (each['state'] != 'PENDING') each,
    ];
    final isOutdated = json['isOutdated'] as bool || _lineIsGone(json);
    final place = _placeOf(json);
    return [
      for (final (index, each) in published.indexed)
        Comment(
          id: codeCommentId(each['fullDatabaseId']),
          author: person(each['author'] as Json?),
          createdOn: _timeOf(each),
          text: textOf(each['body']),
          replyTo: index == 0
              ? null
              : codeCommentId(published.first['fullDatabaseId']),
          place: place,
          isOutdated: isOutdated,
          isResolved: index == 0 && json['isResolved'] as bool,
        ),
    ];
  }

  static bool _isOnFile(Json thread) => thread['subjectType'] == 'FILE';
  static bool _lineIsGone(Json thread) =>
      !_isOnFile(thread) && thread['line'] == null;

  static CommentPlace _placeOf(Json thread) {
    final path = thread['path'] as String;
    if (_isOnFile(thread)) return (path: path, lines: null);
    final isGone = _lineIsGone(thread);
    final last = thread[isGone ? 'originalLine' : 'line'] as int?;
    final first = thread[isGone ? 'originalStartLine' : 'startLine'] as int?;
    final side = thread['diffSide'];
    return (
      path: path,
      lines: last == null
          ? null
          : (
              side: side == 'LEFT' ? FileSide.old : FileSide.now,
              // It can start on the other side, with other numbers.
              first: first != null && thread['startDiffSide'] == side
                  ? math.min(first, last)
                  : last,
              last: last,
            ),
    );
  }

  static Json placeFor(CommentPlace place) => {
    'path': place.path,
    if (place.lines case (:final side, :final first, :final last)) ...{
      'line': last,
      'side': _sideOf(side),
      if (first != last) ...{'start_line': first, 'start_side': _sideOf(side)},
    } else
      'subject_type': 'file',
  };

  static String _sideOf(FileSide side) =>
      side == FileSide.old ? 'LEFT' : 'RIGHT';

  /// GitHub has three kinds of comments, each with its own numbers.
  static String issueCommentId(Object? number) => 'issue:$number';
  static String codeCommentId(Object? number) => 'code:$number';
  static String reviewId(Object? number) => 'review:$number';
}
