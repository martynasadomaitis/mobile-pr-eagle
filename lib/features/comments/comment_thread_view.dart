import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme.dart';
import '../../app/widgets/avatar.dart';
import '../../app/widgets/load_error.dart';
import '../../app/widgets/markdown_text.dart';
import '../../core/age.dart';
import '../../core/models.dart';
import 'comment_threads.dart';
import 'comments.dart';

/// Such as `Lines 12–15`. Lines that are gone have their old number.
String linesLabel(FileLines lines) {
  final (:side, :first, :last) = lines;
  final name = side == FileSide.old ? 'Old line' : 'Line';
  return first == last ? '$name $last' : '${name}s $first–$last';
}

/// A comment and the replies to it. Of a resolved thread, only one line shows
/// until the user opens it.
class CommentThreadView extends ConsumerWidget {
  const CommentThreadView(
    this.id,
    this.thread, {
    super.key,
    required this.target,
    required this.onTarget,
    required this.editedKey,
    required this.isUnfolded,
    required this.onUnfold,
    this.label,
    this.header,
    this.code,
    this.isOpen = true,
    this.onToggle,
  });

  final PullRequestId id;
  final CommentThread thread;

  /// What the user is writing now, if anything.
  final CommentTarget? target;

  /// Called when the user wants to write something.
  final ValueChanged<CommentTarget> onTarget;

  /// Marks the comment that the user is changing, if it is one of these.
  final GlobalKey editedKey;

  /// Whether all of a resolved thread shows, and what to do when the user wants
  /// to change that.
  final bool isUnfolded;
  final VoidCallback onUnfold;

  /// What the thread is about, if that is not clear from its place.
  final String? label;

  /// Shown above the comments instead of the [label], with the buttons at its
  /// end. Without it, they are beside the first name.
  final Widget? header;

  /// Shown below the header.
  final Widget? code;

  /// Whether the replies show.
  final bool isOpen;

  /// Called to show or hide the replies.
  final VoidCallback? onToggle;

  /// Whether the user is answering or changing one of these comments.
  bool get _isWriting {
    final edited = target?.editing?.id;
    return target?.replyTo?.id == thread.id ||
        edited != null && thread.all.any((each) => each.comment.id == edited);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!thread.isResolved) return _all(context, ref);
    // What the user writes about, or could not send, must not get out of sight.
    final mustShow = _isWriting || thread.hasPending;
    final isOpen = isUnfolded || mustShow;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: _ResolvedLine(
                thread,
                label: label,
                isOpen: isOpen,
                onTap: mustShow ? null : onUnfold,
              ),
            ),
            if (isOpen)
              SmallButton(
                'Reopen',
                onPressed: _isBusy(ref)
                    ? null
                    : () => _setResolved(context, ref, isResolved: false),
              ),
          ],
        ),
        if (isOpen) _all(context, ref),
      ],
    );
  }

  /// Whether a thread is being resolved. The next one can move under the finger
  /// then, and must not get the second tap.
  bool _isBusy(WidgetRef ref) => ref.watch(resolvingProvider(id)).isNotEmpty;

  Future<void> _setResolved(
    BuildContext context,
    WidgetRef ref, {
    required bool isResolved,
  }) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref
          .read(resolvingProvider(id).notifier)
          .setResolved(thread.id, isResolved: isResolved);
    } on Object catch (error) {
      // Waits for a message with Undo, because closing it deletes the comment.
      messenger.showSnackBar(SnackBar(content: Text(errorMessage(error))));
    }
  }

  Widget _all(BuildContext context, WidgetRef ref) {
    final replies = thread.replies.length;
    Key? keyOf(ThreadComment each) =>
        target?.editing?.id == each.comment.id ? editedKey : null;
    // What the Git site does not have yet cannot be answered.
    final canReply = thread.first.pending?.kind != PendingKind.add;
    final reply = SmallButton(
      'Reply',
      onPressed: canReply
          ? () => onTarget((
              place: null,
              replyTo: thread.first.comment,
              editing: null,
            ))
          : null,
    );
    final buttons = [
      if (thread.first.comment.canBeAnswered) ...[
        // It would take away what the user is writing about.
        if (canReply &&
            !_isWriting &&
            !thread.isResolved &&
            !thread.first.comment.isDeleted)
          _IconAction(
            Icons.check_circle_outline,
            tooltip: 'Resolve',
            color: context.colors.added,
            onPressed: _isBusy(ref)
                ? null
                : () => _setResolved(context, ref, isResolved: true),
          ),
        reply,
      ],
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (header case final header?)
          Row(
            children: [
              Expanded(child: header),
              ...buttons,
            ],
          )
        else if (label case final label?)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              label,
              style: TextStyle(fontSize: 12, color: context.colors.mutedInk),
            ),
          ),
        ?code,
        _CommentView(
          id,
          thread.first,
          key: keyOf(thread.first),
          target: target,
          onTarget: onTarget,
          actions: [
            if (replies > 0 && onToggle != null)
              SmallButton(
                isOpen
                    ? 'Hide'
                    : replies == 1
                    ? '1 reply'
                    : '$replies replies',
                onPressed: onToggle,
              ),
            if (header == null) ...buttons,
          ],
        ),
        if (isOpen)
          for (final each in thread.replies)
            _CommentView(
              id,
              each,
              key: keyOf(each),
              target: target,
              onTarget: onTarget,
            ),
      ],
    );
  }
}

/// Opens a resolved thread, or folds it again.
class _ResolvedLine extends StatelessWidget {
  const _ResolvedLine(
    this.thread, {
    required this.label,
    required this.isOpen,
    required this.onTap,
  });

  final CommentThread thread;
  final String? label;
  final bool isOpen;
  final VoidCallback? onTap;

  static final _spaces = RegExp(r'\s+');

  @override
  Widget build(BuildContext context) {
    final comment = thread.first.comment;
    final name = comment.author.isMe ? 'You' : comment.author.name;
    final color = context.colors.mutedInk;
    const strong = TextStyle(fontWeight: FontWeight.w600);
    return Semantics(
      button: true,
      expanded: isOpen,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 30),
          child: Row(
            spacing: 5,
            children: [
              Icon(
                Icons.check_circle,
                size: 16,
                color: color,
                semanticLabel: isOpen ? null : 'Resolved',
              ),
              Expanded(
                child: Text.rich(
                  TextSpan(
                    children: isOpen
                        ? const [TextSpan(text: 'Resolved', style: strong)]
                        : [
                            if (label case final label?)
                              TextSpan(text: '$label  ', style: strong),
                            TextSpan(
                              text: comment.isDeleted
                                  ? 'This comment was deleted.'
                                  : '$name: '
                                        '${comment.text.replaceAll(_spaces, ' ')}',
                            ),
                          ],
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 13, color: color),
                ),
              ),
              Icon(
                isOpen ? Icons.expand_less : Icons.expand_more,
                size: 18,
                color: color,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CommentView extends ConsumerWidget {
  const _CommentView(
    this.id,
    this.shown, {
    super.key,
    required this.target,
    required this.onTarget,
    this.actions = const [],
  });

  final PullRequestId id;
  final ThreadComment shown;
  final CommentTarget? target;
  final ValueChanged<CommentTarget> onTarget;
  final List<Widget> actions;

  static TextStyle _muted(BuildContext context) =>
      TextStyle(fontSize: 13, color: context.colors.mutedInk);

  /// Below the name rather than below the picture.
  static const _textPadding = EdgeInsets.fromLTRB(27, 0, 7, 4);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final (:comment, :pending) = shown;
    final isMine = comment.author.isMe && !comment.isDeleted;
    // Doing something else with it would leave the user writing about nothing.
    final isEditing = target?.editing?.id == comment.id;
    void edit() => onTarget((place: null, replyTo: null, editing: comment));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: comment.isDeleted
                  ? Text('This comment was deleted.', style: _muted(context))
                  : _nameAndAge(context),
            ),
            if (isMine && pending == null && !isEditing) ...[
              _IconAction(
                Icons.edit_outlined,
                tooltip: 'Edit your comment',
                color: context.colors.link,
                onPressed: edit,
              ),
              if (comment.canBeDeleted)
                _IconAction(
                  Icons.delete_outline,
                  tooltip: 'Delete your comment',
                  color: context.colors.removed,
                  onPressed: () =>
                      unawaited(_deleteWithUndo(context, ref, id, comment)),
                ),
            ],
            ...actions,
          ],
        ),
        if (!comment.isDeleted)
          Padding(
            padding: _textPadding,
            child: MarkdownText(comment.text, isSmall: true),
          ),
        if (pending?.error case final error?)
          Padding(
            padding: _textPadding,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  errorMessage(error),
                  style: _muted(
                    context,
                  ).copyWith(color: context.colors.removed),
                ),
                if (!isEditing)
                  Transform.translate(
                    // Lines the buttons up with the text above.
                    offset: const Offset(-SmallButton.sidePadding, 0),
                    child: Wrap(
                      children: [
                        SmallButton(
                          'Try again',
                          onPressed: () => ref
                              .read(pendingCommentsProvider(id).notifier)
                              .retry(comment.id),
                        ),
                        SmallButton('Edit', onPressed: edit),
                        SmallButton(
                          'Discard',
                          color: context.colors.removed,
                          onPressed: () => ref
                              .read(pendingCommentsProvider(id).notifier)
                              .discard(comment.id),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _nameAndAge(BuildContext context) {
    final (:comment, :pending) = shown;
    final author = comment.author;
    final status = switch (pending) {
      _ when target?.editing?.id == comment.id => 'editing…',
      null => formatAgeInSentence(comment.createdOn),
      PendingComment(error: _?) => 'not sent',
      PendingComment(kind: PendingKind.add) => 'sending…',
      _ => 'saving…',
    };
    return Row(
      spacing: 7,
      children: [
        Avatar(author, size: 20),
        Expanded(
          child: Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: author.isMe ? 'You' : author.name,
                  style: TextStyle(
                    fontWeight: FontWeight.w600,
                    color: context.colors.ink,
                  ),
                ),
                TextSpan(text: '  $status'),
              ],
            ),
            style: _muted(context),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    );
  }
}

/// A button of only text that takes little space.
class SmallButton extends StatelessWidget {
  const SmallButton(
    this.label, {
    super.key,
    required this.onPressed,
    this.color,
  });

  static const sidePadding = 7.0;

  final String label;
  final VoidCallback? onPressed;

  /// Without one, it looks like a link.
  final Color? color;

  @override
  Widget build(BuildContext context) => TextButton(
    onPressed: onPressed,
    style: TextButton.styleFrom(
      foregroundColor: color ?? context.colors.link,
      minimumSize: const Size(0, 30),
      padding: const EdgeInsets.symmetric(horizontal: sidePadding),
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      visualDensity: VisualDensity.standard,
      textStyle: const TextStyle(
        fontFamily: AppFonts.ui,
        fontSize: 13,
        fontWeight: FontWeight.w600,
      ),
    ),
    child: Text(label, maxLines: 1),
  );
}

class _IconAction extends StatelessWidget {
  const _IconAction(
    this.icon, {
    required this.tooltip,
    required this.color,
    required this.onPressed,
  });

  final IconData icon;
  final String tooltip;
  final Color color;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => IconButton(
    icon: Icon(icon, size: 17),
    tooltip: tooltip,
    color: color,
    onPressed: onPressed,
    padding: EdgeInsets.zero,
    constraints: const BoxConstraints.tightFor(width: 36, height: 30),
    style: const ButtonStyle(tapTargetSize: MaterialTapTargetSize.shrinkWrap),
  );
}

/// Hides a comment, and deletes it once the message with Undo is gone.
Future<void> _deleteWithUndo(
  BuildContext context,
  WidgetRef ref,
  PullRequestId id,
  Comment comment,
) async {
  final messenger = ScaffoldMessenger.of(context);
  // Goes on when the screen is closed.
  final (:undo, :delete) = ref
      .read(pendingCommentsProvider(id).notifier)
      .hide(comment);
  messenger.hideCurrentSnackBar();
  final message = messenger.showSnackBar(
    SnackBar(
      content: const Text('Comment deleted.'),
      // Someone with a screen reader needs time to get there.
      duration: Duration(
        seconds: MediaQuery.accessibleNavigationOf(context) ? 20 : 5,
      ),
      persist: false,
      action: SnackBarAction(
        label: 'Undo',
        textColor: AppColors.beak,
        onPressed: () {},
      ),
    ),
  );
  // Nobody can undo it from another app, and the phone may stop this one there.
  final left = Completer<SnackBarClosedReason>();
  final listener = AppLifecycleListener(
    onHide: () {
      message.close();
      if (!left.isCompleted) left.complete(SnackBarClosedReason.hide);
    },
  );
  final reason = await Future.any([message.closed, left.future]);
  listener.dispose();
  if (reason == SnackBarClosedReason.action) return undo();
  try {
    await delete();
  } on Object catch (error) {
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(errorMessage(error))));
  }
}
