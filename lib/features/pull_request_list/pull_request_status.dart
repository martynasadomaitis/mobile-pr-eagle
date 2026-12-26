import 'package:flutter/material.dart';

import '../../app/theme.dart';
import '../../core/models.dart';

typedef StatusLabel = ({String text, Color color});

/// The most urgent thing to know about an open pull request. [builds] is null
/// until they have loaded, and so is the answer of [mergeChecks]. That one is
/// asked only when nothing is more urgent.
StatusLabel pullRequestStatus(
  PullRequest pullRequest,
  List<BuildResult>? builds, {
  required MergeChecks? Function() mergeChecks,
  required AppColors colors,
}) {
  bool anyBuild(BuildState state) =>
      builds?.any((b) => b.state == state) == true;
  if (anyBuild(BuildState.failed)) {
    return (text: 'Build failed', color: colors.removed);
  }

  if (pullRequest.isDraft) {
    return (text: 'Draft', color: colors.mutedInk);
  }
  final mine = pullRequest.reviewers
      .where((reviewer) => reviewer.person.isMe)
      .firstOrNull
      ?.state;
  if (mine == ReviewState.notReviewed) {
    return (text: 'Needs your review', color: colors.attention);
  }
  if (mine == ReviewState.changesRequested) {
    return (text: 'You requested changes', color: colors.removed);
  }
  if (pullRequest.reviewers.any(
    (r) => r.state == ReviewState.changesRequested,
  )) {
    return (text: 'Changes requested', color: colors.removed);
  }
  if (mine == ReviewState.approved) {
    return (text: 'You approved', color: colors.added);
  }

  final approvals = pullRequest.approvals;
  final checks = mergeChecks();
  final needed = checks?.approvalsNeeded;
  final missing = (needed ?? 1) - approvals;
  if (missing > 0) {
    return (
      text: needed == null
          ? 'Waiting for approval'
          : 'Waiting for $missing approval${missing == 1 ? '' : 's'}',
      color: colors.mutedInk,
    );
  }
  if (anyBuild(BuildState.running)) {
    return (text: 'Build running', color: colors.mutedInk);
  }
  if (anyBuild(BuildState.stopped)) {
    return (text: 'Build stopped', color: colors.attention);
  }
  // Without the builds and the number of approvals, it may not be ready.
  if (builds != null && needed != null) {
    switch (checks?.hasConflicts) {
      case false when checks!.isBlocked:
        return (text: 'Merge blocked', color: colors.attention);
      case false:
        return (text: 'Ready to merge', color: colors.added);
      case true:
        return (text: 'Merge conflicts', color: colors.removed);
      case null:
    }
  }
  return approvals > 0
      ? (text: 'Approved', color: colors.added)
      : (text: 'Open', color: colors.mutedInk);
}
