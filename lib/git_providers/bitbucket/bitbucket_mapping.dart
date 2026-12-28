import '../../core/models.dart';
import '../diff_files.dart';
import '../site_api.dart';
import 'mentions.dart';

/// Turns the answers of Bitbucket into the models of the app. [me] is the id of
/// the signed-in user.
class BitbucketMapping {
  const BitbucketMapping({required this.me, required this.mentions});

  final String me;
  final Mentions mentions;

  /// Only these are asked for, because whole answers are very large.
  static const pullRequestFields = [
    'id',
    'title',
    'state',
    'draft',
    'created_on',
    'comment_count',
    'close_source_branch',
    ..._author,
    'source.branch.name',
    'source.commit.hash',
    'destination.branch.name',
    'destination.branch.merge_strategies',
    'destination.branch.default_merge_strategy',
    'reviewers.uuid',
    'reviewers.display_name',
    'participants.state',
    'participants.user.uuid',
    'participants.user.display_name',
  ];
  static const _author = ['author.uuid', 'author.display_name'];

  static const commentFields = [
    'id',
    'deleted',
    'pending',
    'created_on',
    'content.raw',
    'content.html',
    'user.uuid',
    'user.display_name',
    'parent.id',
    'inline.*',
    'resolution.type',
  ];

  /// Null stands for somebody whose account was deleted.
  Person person(Json? user) {
    final id = user?['uuid'] as String? ?? '';
    return Person(
      id: id,
      name: user?['display_name'] as String? ?? 'Former user',
      isMe: id.isNotEmpty && id == me,
    );
  }

  PullRequest pullRequest(String repository, Json json) {
    final {
      'source': Map<String, dynamic> source,
      'destination': Map<String, dynamic> destination,
    } = json;
    final rendered = json['rendered'] as Json?;
    mentions.learn((rendered?['description'] as Json?)?['html'] as String?);
    final states = {
      for (final each in (json['participants'] as List? ?? []).cast<Json>())
        if (each['user'] case final Json user)
          user['uuid'] as String: (
            person: person(user),
            state: switch (each['state']) {
              'approved' => ReviewState.approved,
              'changes_requested' => ReviewState.changesRequested,
              _ => ReviewState.notReviewed,
            },
          ),
    };
    final asked = [
      for (final user in (json['reviewers'] as List? ?? []).cast<Json>())
        person(user),
    ];
    final branch = destination['branch'] as Json;
    return PullRequest(
      id: (repository: repository, number: json['id'] as int),
      title: json['title'] as String,
      description: mentions.toNames(json['description'] as String? ?? ''),
      author: person(json['author'] as Json?),
      createdOn: DateTime.parse(json['created_on'] as String),
      state: switch (json['state']) {
        'OPEN' => PullRequestState.open,
        'MERGED' => PullRequestState.merged,
        // Also one that was replaced by another.
        _ => PullRequestState.declined,
      },
      isDraft: json['draft'] as bool? ?? false,
      sourceBranch: (source['branch'] as Json)['name'] as String,
      destinationBranch: branch['name'] as String,
      commit: (source['commit'] as Json?)?['hash'] as String? ?? '',
      reviewers: [
        for (final person in asked)
          Reviewer(person, states[person.id]?.state ?? ReviewState.notReviewed),
        for (final (:person, :state) in states.values)
          if (state != ReviewState.notReviewed &&
              !asked.any((each) => each.id == person.id))
            Reviewer(person, state, false),
      ],
      commentCount: json['comment_count'] as int? ?? 0,
      mergeStrategies: _mergeStrategies(branch),
      deletesSourceBranch: json['close_source_branch'] as bool? ?? false,
    );
  }

  static const mergeStrategies = {
    'merge_commit': MergeStrategy.mergeCommit,
    'squash': MergeStrategy.squash,
    'fast_forward': MergeStrategy.fastForward,
    'squash_fast_forward': MergeStrategy.squashFastForward,
    'rebase_fast_forward': MergeStrategy.rebaseFastForward,
    'rebase_merge': MergeStrategy.rebaseMerge,
  };

  static List<MergeStrategy> _mergeStrategies(Json branch) {
    final allowed = {
      mergeStrategies[branch['default_merge_strategy']],
      for (final name in branch['merge_strategies'] as List? ?? [])
        mergeStrategies[name],
    }.nonNulls.toList();
    return allowed.isEmpty ? const [MergeStrategy.mergeCommit] : allowed;
  }

  /// [diff] is the file's own part of the whole diff, if that has loaded.
  /// Without it, every new [commit] makes the file count as changed.
  static ChangedFile changedFile(
    Json json, {
    required String? Function(String path) diff,
    required String commit,
  }) {
    final before = json['old'] as Json?, after = json['new'] as Json?;
    final path = (after ?? before)!['path'] as String;
    final oldPath = before?['path'] as String?;
    final change = after == null
        ? FileChange.deleted
        : before == null
        ? FileChange.added
        : oldPath != path
        ? FileChange.renamed
        : FileChange.modified;
    final itsDiff = diff(path);
    return ChangedFile(
      path: path,
      oldPath: change == FileChange.renamed ? oldPath : null,
      change: change,
      fingerprint: itsDiff == null ? 'commit $commit' : fingerprintOf(itsDiff),
      lines: linesOf(json),
      isBinary: ((after ?? before)!['attributes'] as List? ?? []).contains(
        'binary',
      ),
    );
  }

  /// Where the version before the change is.
  static Uri? oldAddress(Json json) => switch (json['old']) {
    {'links': {'self': {'href': final String address}}} => Uri.parse(address),
    _ => null,
  };

  static LineCounts linesOf(Json json) => (
    added: json['lines_added'] as int? ?? 0,
    removed: json['lines_removed'] as int? ?? 0,
  );

  static BuildResult build(Json json) => BuildResult(
    switch (json['name']) {
      final String name when name.isNotEmpty => name,
      _ => json['key'] as String? ?? 'Build',
    },
    switch (json['state']) {
      'SUCCESSFUL' => BuildState.passed,
      'FAILED' => BuildState.failed,
      'STOPPED' => BuildState.stopped,
      _ => BuildState.running,
    },
  );

  /// [json] is every comment, oldest first. Leaves out those that nobody can
  /// see any more, and the user's own ones that are not published yet.
  List<Comment> comments(List<Json> json) {
    // First, because a name must not be mixed up with a longer one.
    for (final each in json) {
      _learnMentions(each);
    }
    final all = <String, Comment>{};
    for (final each in json) {
      if (each['pending'] == true) continue;
      final comment = this.comment(each);
      final parent = all[comment.replyTo];
      // The place of a reply can differ from that of its thread.
      all[comment.id] = parent == null
          ? comment
          : comment.copyWith(
              place: parent.place,
              isOutdated: parent.isOutdated,
            );
    }
    final answered = <String>{};
    for (final comment in all.values.toList().reversed) {
      if (comment.isDeleted && !answered.contains(comment.id)) {
        all.remove(comment.id);
      } else if (comment.replyTo case final parent?) {
        answered.add(parent);
      }
    }
    return all.values.toList();
  }

  Comment comment(Json json) {
    final content = json['content'] as Json?;
    final inline = json['inline'] as Json?;
    final isDeleted = json['deleted'] as bool? ?? false;
    _learnMentions(json);
    return Comment(
      id: '${json['id']}',
      author: person(json['user'] as Json?),
      createdOn: DateTime.parse(json['created_on'] as String),
      text: isDeleted ? '' : mentions.toNames(content?['raw'] as String? ?? ''),
      replyTo: switch (json['parent']) {
        {'id': final int id} => '$id',
        _ => null,
      },
      place: inline == null ? null : _placeOf(inline),
      isOutdated: inline?['outdated'] as bool? ?? false,
      isDeleted: isDeleted,
      isResolved: json['resolution'] != null,
    );
  }

  void _learnMentions(Json comment) =>
      mentions.learn((comment['content'] as Json?)?['html'] as String?);

  static CommentPlace _placeOf(Json inline) {
    FileLines? lines(FileSide side, String last, String first) =>
        switch (inline[last]) {
          final int last => (
            side: side,
            first: inline[first] as int? ?? last,
            last: last,
          ),
          _ => null,
        };
    return (
      path: inline['path'] as String,
      // An unchanged line has a number on both sides.
      lines:
          lines(FileSide.now, 'to', 'start_to') ??
          lines(FileSide.old, 'from', 'start_from'),
    );
  }

  static Json inlineFor(CommentPlace place) => {
    'path': place.path,
    if (place.lines case (:final side, :final first, :final last)) ...{
      if (side == FileSide.now) 'to': last else 'from': last,
      if (first != last)
        if (side == FileSide.now) 'start_to': first else 'start_from': first,
    },
  };
}
