import 'package:flutter/material.dart';

import '../../app/theme.dart';
import '../../core/conflicts.dart';
import '../comments/comment_thread_view.dart';
import 'code_document.dart';

/// Below the lines of a [Conflict]. Shows what the other branch has there.
class ConflictRow extends StatelessWidget {
  const ConflictRow(
    this.conflict, {
    super.key,
    required this.branch,
    required this.wraps,
    required this.isOpen,
    required this.onToggle,
  });

  final Conflict conflict;

  /// The name of the other branch.
  final String branch;

  /// Whether long lines wrap, as in the code around it.
  final bool wraps;
  final bool isOpen;
  final VoidCallback onToggle;

  /// More is not worth reading here, and would be slow.
  static const _mostLines = 200;
  static const _mostCharacters = 1000;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      ConflictNote(
        'Conflict with $branch',
        action: SmallButton(
          isOpen ? 'Hide' : 'Show theirs',
          onPressed: onToggle,
        ),
      ),
      if (isOpen)
        Container(
          color: context.colors.ground,
          foregroundDecoration: const BoxDecoration(
            border: Border(left: BorderSide(color: AppColors.beak, width: 4)),
          ),
          child: conflict.others.isEmpty ? _nothing(context) : _code(context),
        ),
    ],
  );

  Widget _nothing(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
    child: Text(
      '$branch has nothing here.',
      style: TextStyle(fontSize: 13, color: context.colors.mutedInk),
    ),
  );

  Widget _code(BuildContext context) {
    final lines = conflict.others;
    final more = lines.length - _mostLines;
    final text = Text(
      [
        for (final line in lines.take(_mostLines))
          CodeLine(
            line.length > _mostCharacters
                ? '${line.characters.take(_mostCharacters)}…'
                : line,
          ).display,
        if (more > 0) '… $more more ${more == 1 ? 'line' : 'lines'}',
      ].join('\n'),
      softWrap: wraps,
      style: TextStyle(
        fontFamily: AppFonts.code,
        fontFeatures: AppFonts.codeFeatures,
        fontSize: 13,
        height: 1.55,
        color: context.colors.ink,
      ),
    );
    const padding = EdgeInsets.symmetric(horizontal: 12, vertical: 6);
    return SelectionArea(
      child: wraps
          ? Padding(padding: padding, child: text)
          : SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: padding,
              child: text,
            ),
    );
  }
}

/// Something about merge conflicts, in their yellow.
class ConflictNote extends StatelessWidget {
  const ConflictNote(this.text, {super.key, this.action});

  final String text;
  final Widget? action;

  @override
  Widget build(BuildContext context) => Container(
    constraints: const BoxConstraints(minHeight: 32),
    color: context.colors.ground,
    foregroundDecoration: const BoxDecoration(
      border: Border(left: BorderSide(color: AppColors.beak, width: 4)),
    ),
    padding: const EdgeInsets.only(left: 12, right: 5),
    child: Row(
      spacing: 6,
      children: [
        const ExcludeSemantics(
          child: Icon(Icons.warning_rounded, size: 16, color: AppColors.beak),
        ),
        Expanded(
          child: Text(
            text,
            maxLines: action == null ? null : 1,
            overflow: action == null ? null : TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: context.colors.ink,
            ),
          ),
        ),
        ?action,
      ],
    ),
  );
}
