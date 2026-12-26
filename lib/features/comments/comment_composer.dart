import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/widgets/dark_header.dart';
import '../../app/widgets/text_box.dart';
import '../../core/models.dart';
import 'comment_thread_view.dart';
import 'comments.dart';

/// Where the user writes a comment, a reply or a change to a comment. Keeps
/// what was written until it is sent or cancelled.
class CommentComposer extends ConsumerStatefulWidget {
  /// Another [target] starts with another text.
  CommentComposer(this.id, {required this.target, required this.onClose})
    : super(
        key: ValueKey((target.place, target.replyTo?.id, target.editing?.id)),
      );

  final PullRequestId id;
  final CommentTarget target;

  /// Called after sending and after cancelling.
  final VoidCallback onClose;

  @override
  ConsumerState<CommentComposer> createState() => _CommentComposerState();
}

class _CommentComposerState extends ConsumerState<CommentComposer> {
  late final Drafts _drafts = ref.read(draftsProvider);
  late final _text = TextEditingController(
    text:
        _drafts.of(widget.id, widget.target) ??
        widget.target.editing?.text ??
        '',
  );

  /// The one for a comment on the whole pull request is always there.
  bool get _isMain => widget.target == onPullRequest;

  @override
  void initState() {
    super.initState();
    final editing = widget.target.editing;
    if (editing == null) return;
    // It can be deleted or discarded on another screen.
    ref.listenManual(threadsProvider(widget.id), fireImmediately: true, (
      _,
      threads,
    ) {
      if (threads == null) return;
      final all = threads.expand((thread) => thread.all);
      if (all.any((each) => each.comment.id == editing.id)) return;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        // Text that the user has changed stays, and sending tells the reason.
        if (mounted && _text.text == editing.text) widget.onClose();
      });
    });
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _close() {
    _drafts.forget(widget.id, widget.target);
    _text.clear();
    FocusScope.of(context).unfocus();
    widget.onClose();
  }

  void _send() {
    final comments = ref.read(pendingCommentsProvider(widget.id).notifier);
    final (:place, :replyTo, :editing) = widget.target;
    final text = _text.text.trim();
    // A second tap comes after the first one has cleared it.
    if (text.isEmpty) return;
    if (editing == null) {
      comments.add(text, place: place, replyTo: replyTo);
    } else {
      comments.edit(editing, text);
    }
    _close();
  }

  String get _label {
    final (:place, :replyTo, :editing) = widget.target;
    if (editing != null) return 'Edit your comment';
    if (replyTo != null) {
      final author = replyTo.author;
      return replyTo.isDeleted
          ? 'Reply'
          : 'Reply to ${author.isMe ? 'your comment' : author.name}';
    }
    final lines = place?.lines;
    return lines == null
        ? 'Write a comment'
        : 'Comment on ${linesLabel(lines).toLowerCase()}';
  }

  @override
  Widget build(BuildContext context) {
    final isCompact = DarkHeader.isCompact(context);
    final cancel = SmallButton('Cancel', onPressed: _close);
    return Padding(
      padding: EdgeInsets.fromLTRB(14, _isMain || isCompact ? 7 : 2, 10, 7),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (!_isMain && !isCompact)
            Row(
              children: [
                Expanded(
                  child: Text(
                    _label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                cancel,
              ],
            ),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: TextField(
                  controller: _text,
                  onChanged: (text) =>
                      _drafts.keep(widget.id, widget.target, text),
                  autofocus: !_isMain,
                  minLines: 1,
                  maxLines: isCompact ? 2 : 6,
                  textCapitalization: TextCapitalization.sentences,
                  style: const TextStyle(fontSize: 16, height: 1.3),
                  decoration: textBox(
                    context,
                    hint: isCompact ? _label : 'Write a comment',
                  ),
                ),
              ),
              const SizedBox(width: 8),
              if (!_isMain && isCompact) cancel,
              ListenableBuilder(
                listenable: _text,
                builder: (context, _) => IconButton.filled(
                  icon: const Icon(Icons.arrow_upward, size: 21),
                  tooltip: widget.target.editing == null ? 'Send' : 'Save',
                  onPressed: _text.text.trim().isEmpty ? null : _send,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints.tightFor(
                    width: 42,
                    height: 41,
                  ),
                  style: IconButton.styleFrom(
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
