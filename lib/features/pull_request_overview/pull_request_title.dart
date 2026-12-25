import 'package:flutter/material.dart';

import '../../app/theme.dart';
import '../../core/models.dart';

class PullRequestTitle extends StatelessWidget {
  const PullRequestTitle(this.title, {super.key});

  final String title;

  @override
  Widget build(BuildContext context) => Text(
    title,
    style: const TextStyle(
      fontSize: 24,
      height: 1.2,
      fontWeight: FontWeight.w700,
      letterSpacing: -0.24,
    ),
  );
}

/// The source and destination branch, on as many lines as they need.
class Branches extends StatelessWidget {
  const Branches(this.pullRequest, {super.key});

  final PullRequest pullRequest;

  @override
  Widget build(BuildContext context) => Text.rich(
    TextSpan(
      children: [
        TextSpan(text: pullRequest.sourceBranch),
        const WidgetSpan(
          alignment: PlaceholderAlignment.middle,
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: 8),
            child: Icon(
              Icons.arrow_forward,
              size: 14,
              color: AppColors.beak,
              semanticLabel: 'into',
            ),
          ),
        ),
        TextSpan(text: pullRequest.destinationBranch),
      ],
    ),
    style: const TextStyle(
      fontFamily: AppFonts.code,
      fontSize: 12,
      color: AppColors.mutedInk,
    ),
  );
}
