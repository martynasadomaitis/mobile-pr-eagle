import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme.dart';
import '../../app/widgets/load_error.dart';
import '../../app/widgets/text_box.dart';
import '../../app/widgets/toolbar.dart';
import '../../core/models.dart';
import '../../git_providers/providers.dart';

/// Changes the title and the description of a pull request.
class EditScreen extends ConsumerStatefulWidget {
  const EditScreen(this.id, {super.key});

  final PullRequestId id;

  @override
  ConsumerState<EditScreen> createState() => _EditScreenState();
}

typedef _Texts = ({String title, String description});

_Texts _textsOf(PullRequest pullRequest) =>
    (title: pullRequest.title.trim(), description: pullRequest.description);

/// The text with both changes to it, or null when they are at odds.
String? _merge(
  String original, {
  required String mine,
  required String theirs,
}) => mine == original || mine == theirs
    ? theirs
    : theirs == original
    ? mine
    : null;

class _EditScreenState extends ConsumerState<EditScreen> {
  final _title = TextEditingController();
  final _description = TextEditingController();
  late final _fields = Listenable.merge([_title, _description]);

  /// What the user started from, or null until it has loaded.
  _Texts? _original;
  bool _isSaving = false;

  @override
  void dispose() {
    _title.dispose();
    _description.dispose();
    super.dispose();
  }

  _Texts get _written =>
      (title: _title.text.trim(), description: _description.text);
  bool get _isChanged => _original != null && _written != _original;

  void _startFrom(_Texts texts) {
    _original = texts;
    _title.text = texts.title;
    _description.text = texts.description;
  }

  Future<void> _save() async {
    if (_isSaving) return;
    final id = widget.id;
    final provider = ref.read(gitProviderProvider);
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    setState(() => _isSaving = true);
    try {
      final latest = _textsOf(await provider.pullRequest(id));
      if (!mounted) return;
      final mine = _written, original = _original!;
      final title = _merge(
        original.title,
        mine: mine.title,
        theirs: latest.title,
      );
      final description = _merge(
        original.description,
        mine: mine.description,
        theirs: latest.description,
      );
      if (title == null || description == null) {
        final keepsMine = await _askWhichToKeep();
        if (!mounted || keepsMine == null) return;
        if (!keepsMine) {
          _original = latest;
          _title.text = title ?? latest.title;
          _description.text = description ?? latest.description;
          return;
        }
      }
      await provider.editPullRequest(
        id,
        title: title ?? mine.title,
        description: description ?? mine.description,
      );
      if (mounted) navigator.pop();
    } on Object catch (error) {
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(errorMessage(error))));
    } finally {
      // Also after an error, because only the answer may have got lost.
      if (mounted) {
        ref
          ..invalidate(pullRequestProvider(id))
          ..invalidate(pullRequestsProvider);
        setState(() => _isSaving = false);
      }
    }
  }

  /// Whether to keep what the user wrote, or null to go on writing.
  Future<bool?> _askWhichToKeep() => _ask(
    title: 'Someone else changed this',
    text:
        'The title or the description was changed while you were writing. '
        'Which version do you want to keep?',
    no: 'Use theirs',
    yes: 'Keep mine',
  );

  Future<void> _askToLeave() async {
    final navigator = Navigator.of(context);
    final leaves = await _ask(
      title: 'Discard your changes?',
      text: 'The title and the description stay as they were.',
      no: 'Go on writing',
      yes: 'Discard',
    );
    if ((leaves ?? false) && mounted) navigator.pop();
  }

  Future<bool?> _ask({
    required String title,
    required String text,
    required String no,
    required String yes,
  }) => showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: Text(text),
      actions: [
        for (final (label, answer) in [(no, false), (yes, true)])
          TextButton(
            style: TextButton.styleFrom(foregroundColor: AppColors.link),
            onPressed: () => Navigator.pop(context, answer),
            child: Text(label),
          ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final provider = pullRequestProvider(widget.id);
    final loaded = ref.watch(provider);
    if (loaded.value case final pullRequest? when _original == null) {
      _startFrom(_textsOf(pullRequest));
    }
    return ListenableBuilder(
      listenable: _fields,
      builder: (context, child) => PopScope(
        canPop: !_isChanged && !_isSaving,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop && !_isSaving) unawaited(_askToLeave());
        },
        child: ToolbarScreen(
          backgroundColor: AppColors.surface,
          toolbar: Toolbar(
            title: 'Edit #${widget.id.number}',
            actions: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10),
                child: TextButton(
                  onPressed: _isChanged && !_isSaving && _written.title != ''
                      ? _save
                      : null,
                  style: TextButton.styleFrom(
                    backgroundColor: AppColors.beak,
                    foregroundColor: AppColors.ink,
                    disabledBackgroundColor: AppColors.inkRaised,
                    disabledForegroundColor: AppColors.onInkMuted,
                    minimumSize: const Size(64, 32),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                    textStyle: const TextStyle(
                      fontFamily: AppFonts.ui,
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  child: Text(_isSaving ? 'Saving…' : 'Save'),
                ),
              ),
            ],
          ),
          child: child!,
        ),
      ),
      child: SafeArea(
        top: false,
        child: _original != null
            ? _form()
            : loaded.hasFailed
            ? LoadError(
                error: loaded.error!,
                onRetry: () => ref.invalidate(provider),
              )
            : const Center(child: CircularProgressIndicator()),
      ),
    );
  }

  Widget _form() => ListView(
    padding: const EdgeInsets.fromLTRB(16, Toolbar.rowHeight + 14, 16, 24),
    children: [
      LabeledField(
        'Title',
        field: TextField(
          controller: _title,
          enabled: !_isSaving,
          maxLines: null,
          // Wraps, but has no line breaks.
          keyboardType: TextInputType.text,
          textInputAction: TextInputAction.next,
          inputFormatters: [
            FilteringTextInputFormatter.deny('\n', replacementString: ' '),
          ],
          textCapitalization: TextCapitalization.sentences,
          style: const TextStyle(
            fontSize: 18,
            height: 1.3,
            fontWeight: FontWeight.w600,
          ),
          decoration: textBox(),
        ),
      ),
      const SizedBox(height: 14),
      LabeledField(
        'Description',
        note: 'Markdown works here',
        field: TextField(
          controller: _description,
          enabled: !_isSaving,
          minLines: 8,
          maxLines: null,
          textCapitalization: TextCapitalization.sentences,
          style: const TextStyle(fontSize: 16, height: 1.45),
          decoration: textBox(),
        ),
      ),
    ],
  );
}
