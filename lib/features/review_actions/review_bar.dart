import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/router.dart';
import '../../app/theme.dart';
import '../../app/widgets/action_button.dart';
import '../../app/widgets/load_error.dart';
import '../../app/widgets/text_box.dart';
import '../../core/models.dart';
import '../../git_providers/providers.dart';
import 'review_actions.dart';

/// Decline, Approve and Merge, within reach of a thumb.
class ReviewBar extends ConsumerWidget {
  const ReviewBar(this.pullRequest, {super.key});

  final PullRequest pullRequest;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final id = pullRequest.id;
    final isApproved = pullRequest.isApprovedByMe;
    final hasConflicts =
        ref.watch(mergeChecksProvider(id)).current?.hasConflicts ?? false;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
      child: Row(
        spacing: 8,
        children: [
          Expanded(
            child: ActionButton(
              'Decline',
              color: context.colors.removed,
              isFilled: false,
              onPressed: () => unawaited(_askToDecline(context, id)),
            ),
          ),
          Expanded(
            child: MergeSemantics(
              child: Semantics(
                toggled: isApproved,
                child: ActionButton(
                  isApproved ? 'Approved' : 'Approve',
                  color: context.colors.added,
                  isFilled: isApproved,
                  onPressed: () =>
                      unawaited(_setApproved(context, ref, !isApproved)),
                ),
              ),
            ),
          ),
          Expanded(
            child: ActionButton(
              'Merge',
              onPressed: hasConflicts
                  ? null
                  : () => unawaited(context.push(mergePath(id))),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _setApproved(
    BuildContext context,
    WidgetRef ref,
    bool isApproved,
  ) async {
    final id = pullRequest.id;
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref
          .read(reviewActionsProvider(id).notifier)
          .setApproved(isApproved);
    } on Object catch (error) {
      // The user may be looking at something else by now.
      final failed = isApproved ? 'was not approved' : 'is still approved';
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text('${id.label} $failed. ${errorMessage(error)}'),
          ),
        );
    }
  }
}

Future<void> _askToDecline(BuildContext context, PullRequestId id) =>
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      // Dragging would close it while the request is on its way.
      enableDrag: false,
      backgroundColor: context.colors.surface,
      builder: (_) => _DeclineSheet(id),
    );

class _DeclineSheet extends ConsumerStatefulWidget {
  const _DeclineSheet(this.id);

  final PullRequestId id;

  @override
  ConsumerState<_DeclineSheet> createState() => _DeclineSheetState();
}

class _DeclineSheetState extends ConsumerState<_DeclineSheet> {
  late final _kept = ref.read(declineReasonProvider(widget.id));
  late final _reason = TextEditingController(text: _kept.text);
  bool _isSending = false;
  Object? _error;

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  Future<void> _decline() async {
    if (_isSending) return;
    setState(() {
      _isSending = true;
      _error = null;
    });
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    try {
      await ref.read(reviewActionsProvider(widget.id).notifier).decline();
    } on Object catch (error) {
      if (!mounted) return;
      return setState(() {
        _isSending = false;
        _error = error;
      });
    }
    if (mounted) navigator.pop();
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        const SnackBar(content: Text('The pull request was declined.')),
      );
  }

  @override
  Widget build(BuildContext context) {
    // Keeps the actions while this is open.
    ref.watch(reviewActionsProvider(widget.id));
    return PopScope(
      canPop: !_isSending,
      child: SafeArea(
        child: SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(
            20,
            20,
            20,
            12 + MediaQuery.viewInsetsOf(context).bottom,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'Decline this pull request?',
                style: TextStyle(fontSize: 21, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 8),
              Text(
                "A declined pull request can't be reopened. The branch stays.",
                style: TextStyle(
                  fontSize: 15,
                  height: 1.45,
                  color: context.colors.mutedInk,
                ),
              ),
              const SizedBox(height: 12),
              LabeledField(
                'Reason (optional, posted as a comment)',
                field: TextField(
                  controller: _reason,
                  onChanged: (text) => _kept.text = text,
                  enabled: !_isSending,
                  minLines: 2,
                  maxLines: 5,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: textBox(context),
                ),
              ),
              if (_error case final error?)
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: ErrorText(error),
                ),
              const SizedBox(height: 14),
              ActionButton(
                'Decline pull request',
                color: context.colors.removed,
                isBusy: _isSending,
                onPressed: _decline,
              ),
              const SizedBox(height: 4),
              TextButton(
                onPressed: _isSending ? null : () => Navigator.pop(context),
                style: TextButton.styleFrom(
                  foregroundColor: context.colors.ink,
                  minimumSize: const Size(0, 44),
                  textStyle: const TextStyle(
                    fontFamily: AppFonts.ui,
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                child: const Text('Keep it open'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
