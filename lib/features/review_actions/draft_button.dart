import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme.dart';
import '../../app/widgets/load_error.dart';
import '../../core/models.dart';
import 'review_actions.dart';

/// Turns an open pull request into a draft, or a draft into one that is ready
/// for review.
class DraftButton extends ConsumerStatefulWidget {
  const DraftButton(this.pullRequest, {super.key});

  final PullRequest pullRequest;

  @override
  ConsumerState<DraftButton> createState() => _DraftButtonState();
}

class _DraftButtonState extends ConsumerState<DraftButton> {
  bool _isSending = false;

  Future<void> _change() async {
    if (_isSending) return;
    setState(() => _isSending = true);
    final PullRequest(:id, :isDraft) = widget.pullRequest;
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(reviewActionsProvider(id).notifier).setDraft(!isDraft);
    } on Object catch (error) {
      // The user may be looking at something else by now.
      final failed = isDraft ? 'is still a draft' : 'was not made a draft';
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text('${id.label} $failed. ${errorMessage(error)}'),
          ),
        );
    } finally {
      if (mounted) setState(() => _isSending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDraft = widget.pullRequest.isDraft;
    final label = isDraft ? 'Mark as ready' : 'Convert to draft';
    final foreground = isDraft ? AppColors.onBright : context.colors.ink;
    return TextButton(
      onPressed: _isSending ? null : () => unawaited(_change()),
      style: TextButton.styleFrom(
        foregroundColor: foreground,
        disabledForegroundColor: context.colors.mutedInk,
        backgroundColor: isDraft ? AppColors.beak : null,
        disabledBackgroundColor: isDraft ? context.colors.divider : null,
        side: isDraft ? null : BorderSide(color: context.colors.mutedInk),
        minimumSize: const Size(0, 32),
        padding: const EdgeInsets.symmetric(horizontal: 10),
        tapTargetSize: MaterialTapTargetSize.padded,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        textStyle: const TextStyle(
          fontFamily: AppFonts.ui,
          fontSize: 14,
          fontWeight: FontWeight.w600,
        ),
      ),
      child: Text(label),
    );
  }
}
