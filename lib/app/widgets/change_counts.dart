import 'package:flutter/material.dart';

import '../../core/models.dart';
import '../theme.dart';

/// Lines added and removed, such as `+86 −23`.
class ChangeCounts extends StatelessWidget {
  const ChangeCounts(this.lines, {super.key});

  final LineCounts lines;

  @override
  Widget build(BuildContext context) => Text.rich(
    TextSpan(
      style: const TextStyle(fontFamily: AppFonts.code, fontSize: 12),
      children: [
        TextSpan(
          text: '+${lines.added}',
          style: const TextStyle(color: AppColors.added),
        ),
        TextSpan(
          text: ' −${lines.removed}',
          style: const TextStyle(color: AppColors.removed),
        ),
      ],
    ),
    semanticsLabel: '${lines.added} lines added, ${lines.removed} removed',
    maxLines: 1,
  );
}

class CommentCount extends StatelessWidget {
  const CommentCount(this.count, {super.key});

  final int count;

  @override
  Widget build(BuildContext context) => Semantics(
    label: count == 1 ? '1 comment' : '$count comments',
    excludeSemantics: true,
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Icon(
          Icons.chat_bubble_outline,
          size: 14,
          color: AppColors.mutedInk,
        ),
        const SizedBox(width: 4),
        Text(
          '$count',
          style: const TextStyle(fontSize: 13, color: AppColors.mutedInk),
        ),
      ],
    ),
  );
}
