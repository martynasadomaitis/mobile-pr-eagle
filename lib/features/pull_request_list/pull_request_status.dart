import 'package:flutter/material.dart';

import '../../app/theme.dart';
import '../../core/models.dart';

typedef StatusLabel = ({String text, Color color});

/// The most urgent thing to know about an open pull request. [builds] is null
/// until they have loaded, and so is the answer of [hasConflicts]. That one is
/// asked only when nothing else stands in the way of merging.
StatusLabel pullRequestStatus(
  PullRequest pullRequest,
  List<BuildResult>? builds, {
  required bool? Function() hasConflicts,
}) {
  bool anyBuild(BuildState state) =>
      builds?.any((b) => b.state == state) == true;
  if (anyBuild(BuildState.failed)) {
    return (text: 'Build failed', color: AppColors.removed);
  }

  final mine = pullRequest.reviewers
      .where((reviewer) => reviewer.person.isMe)
      .firstOrNull
      ?.state;
  if (mine == ReviewState.notReviewed) {
    return (text: 'Needs your review', color: AppColors.attention);
  }
  if (mine == ReviewState.changesRequested) {
    return (text: 'You requested changes', color: AppColors.removed);
  }
  if (pullRequest.reviewers.any(
    (r) => r.state == ReviewState.changesRequested,
  )) {
    return (text: 'Changes requested', color: AppColors.removed);
  }
  if (mine == ReviewState.approved) {
    return (text: 'You approved', color: AppColors.added);
  }

  final approvals = pullRequest.approvals;
  final missing = (pullRequest.approvalsNeeded ?? 1) - approvals;
  if (missing > 0) {
    return (
      text: pullRequest.approvalsNeeded == null
          ? 'Waiting for approval'
          : 'Waiting for $missing approval${missing == 1 ? '' : 's'}',
      color: AppColors.mutedInk,
    );
  }
  if (anyBuild(BuildState.running)) {
    return (text: 'Build running', color: AppColors.mutedInk);
  }
  if (anyBuild(BuildState.stopped)) {
    return (text: 'Build stopped', color: AppColors.attention);
  }
  // Without the builds and the number of approvals, it may not be ready.
  if (builds != null && pullRequest.approvalsNeeded != null) {
    switch (hasConflicts()) {
      case false:
        return (text: 'Ready to merge', color: AppColors.added);
      case true:
        return (text: 'Merge conflicts', color: AppColors.removed);
      case null:
    }
  }
  return approvals > 0
      ? (text: 'Approved', color: AppColors.added)
      : (text: 'Open', color: AppColors.mutedInk);
}
