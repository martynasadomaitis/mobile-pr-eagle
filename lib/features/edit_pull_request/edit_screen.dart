import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme.dart';
import '../../app/widgets/ask.dart';
import '../../app/widgets/load_error.dart';
import '../../app/widgets/text_box.dart';
import '../../app/widgets/toolbar.dart';
import '../../core/models.dart';
import '../../git_providers/providers.dart';
import '../../git_providers/session.dart';

/// Changes the title and the description of a pull request.
class EditScreen extends ConsumerStatefulWidget {
  const EditScreen(this.id, {super.key});

  final PullRequestId id;

  @override
  ConsumerState<EditScreen> createState() => _EditScreenState();
}

typedef _Texts = ({String title, String description});

/// What the user wrote and has neither saved nor discarded, with what they
/// started from. The screen closes when their token expires.
final _unsavedProvider = Provider(
  (ref) => ref
      .watch(unsentProvider)
      .keep(
        EditScreen,
        () => <PullRequestId, ({_Texts original, _Texts written})>{},
      ),
);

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
  late final _unsaved = ref.read(_unsavedProvider);

  @override
  void initState() {
    super.initState();
    _fields.addListener(_keepUnsaved);
  }

  @override
  void dispose() {
    _title.dispose();
    _description.dispose();
    super.dispose();
  }

  _Texts get _written =>
      (title: _title.text.trim(), description: _description.text);
  bool get _isChanged => _original != null && _written != _original;

  void _keepUnsaved() {
    final original = _original;
    if (original == null) return;
    if (_isChanged) {
      _unsaved[widget.id] = (original: original, written: _written);
    } else {
      _unsaved.remove(widget.id);
    }
  }

  void _start({required _Texts original, required _Texts written}) {
    _original = null;
    _title.text = written.title;
    _description.text = written.description;
    _original = original;
    _keepUnsaved();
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
          return _start(
            original: latest,
            written: (
              title: title ?? latest.title,
              description: description ?? latest.description,
            ),
          );
        }
      }
      await provider.editPullRequest(
        id,
        title: title ?? mine.title,
        description: description ?? mine.description,
      );
      _unsaved.remove(id);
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
  Future<bool?> _askWhichToKeep() => ask(
    context,
    title: 'Someone else changed this',
    text:
        'The title or the description was changed while you were writing. '
        'Which version do you want to keep?',
    no: 'Use theirs',
    yes: 'Keep mine',
  );

  Future<void> _askToLeave() async {
    final navigator = Navigator.of(context);
    final leaves = await ask(
      context,
      title: 'Discard your changes?',
      text: 'The title and the description stay as they were.',
      no: 'Go on writing',
      yes: 'Discard',
    );
    if (!(leaves ?? false) || !mounted) return;
    _unsaved.remove(widget.id);
    navigator.pop();
  }

  @override
  Widget build(BuildContext context) {
    final provider = pullRequestProvider(widget.id);
    final loaded = ref.watch(provider);
    if (loaded.value case final pullRequest? when _original == null) {
      final texts = _textsOf(pullRequest);
      final unsaved = _unsaved[widget.id];
      _start(
        original: unsaved?.original ?? texts,
        written: unsaved?.written ?? texts,
      );
    }
    return ListenableBuilder(
      listenable: _fields,
      builder: (context, child) => PopScope(
        canPop: !_isChanged && !_isSaving,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop && !_isSaving) unawaited(_askToLeave());
        },
        child: ToolbarScreen(
          backgroundColor: context.colors.surface,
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
                    foregroundColor: AppColors.onBright,
                    disabledBackgroundColor: context.colors.barRaised,
                    disabledForegroundColor: AppColors.onBarMuted,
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
          decoration: textBox(context),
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
          decoration: textBox(context),
        ),
      ),
    ],
  );
}
