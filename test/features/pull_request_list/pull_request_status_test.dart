import 'package:flutter_test/flutter_test.dart';
import 'package:pr_eagle/app/theme.dart';
import 'package:pr_eagle/core/models.dart';
import 'package:pr_eagle/features/pull_request_list/pull_request_status.dart';

void main() {
  const me = Person(id: '1', name: 'Me', isMe: true);
  const other = Person(id: '2', name: 'Other');
  const passed = [BuildResult('Build', BuildState.passed)];

  String status(
    List<Reviewer> reviewers, {
    int? needed = 1,
    List<BuildResult>? builds = passed,
    bool? conflicts = false,
    bool isBlocked = false,
    bool isDraft = false,
  }) => pullRequestStatus(
    PullRequest(
      id: (repository: 'a/b', number: 1),
      title: '',
      author: other,
      createdOn: DateTime(2026),
      sourceBranch: 'a',
      destinationBranch: 'b',
      commit: 'c',
      reviewers: reviewers,
      isDraft: isDraft,
    ),
    builds,
    mergeChecks: () => (
      approvalsNeeded: needed,
      hasConflicts: conflicts,
      isBlocked: isBlocked,
    ),
    colors: AppColors.light,
  ).text;

  test('shows the most urgent thing first', () {
    const approved = Reviewer(other, ReviewState.approved);
    const changes = Reviewer(other, ReviewState.changesRequested);
    const failed = [...passed, BuildResult('Lint', BuildState.failed)];
    expect(status([const Reviewer(me)], builds: failed), 'Build failed');
    expect(status([changes, const Reviewer(me)]), 'Needs your review');
    expect(status([approved, changes]), 'Changes requested');
    const iApproved = Reviewer(me, ReviewState.approved);
    expect(status([iApproved, changes]), 'Changes requested');
    expect(status([iApproved, approved]), 'You approved');
    expect(status([approved], needed: 3), 'Waiting for 2 approvals');
    expect(status([], needed: null), 'Waiting for approval');
    expect(
      status([approved], builds: [const BuildResult('B', BuildState.running)]),
      'Build running',
    );
    expect(status([approved], conflicts: true), 'Merge conflicts');
    expect(status([approved]), 'Ready to merge');
    expect(status([approved], isBlocked: true), 'Merge blocked');
    expect(status([approved], isDraft: true), 'Draft');
  });

  test('does not call it ready while something is unknown', () {
    const approved = Reviewer(other, ReviewState.approved);
    const stopped = [BuildResult('B', BuildState.stopped)];
    expect(status([approved], builds: stopped), 'Build stopped');
    expect(status([approved], builds: null), 'Approved');
    expect(status([approved], conflicts: null), 'Approved');
    expect(status([approved], needed: null), 'Approved');
    expect(status([], needed: 0, builds: null), 'Open');
  });
}
