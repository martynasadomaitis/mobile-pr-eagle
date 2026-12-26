import 'package:flutter/material.dart';

import '../../app/theme.dart';
import '../../core/models.dart';
import 'file_page.dart';

/// Shows or hides the unchanged lines of a [Gap].
class GapRow extends StatelessWidget implements PreferredSizeWidget {
  const GapRow(
    this.gap, {
    super.key,
    required this.shown,
    required this.onShow,
  });

  final Gap gap;
  final Shown shown;
  final ValueChanged<Shown> onShow;

  /// How many lines the arrows add.
  static const step = 20;

  @override
  Size get preferredSize => const Size.fromHeight(40);

  @override
  Widget build(BuildContext context) {
    final isOpen = gap.hidden == 0;
    // With only a few more lines than that, showing all of them is as good.
    final hasSteps = gap.hidden > 2 * step;
    final count = isOpen ? gap.count : gap.hidden;
    final lines = count == 1 ? '1 unchanged line' : '$count unchanged lines';
    return SizedBox(
      height: preferredSize.height,
      child: Material(
        color: context.colors.ground,
        child: Row(
          children: [
            if (hasSteps && !gap.isFirst)
              _step(
                context,
                Icons.keyboard_arrow_down,
                'Show $step more lines below the code above',
                (top: shown.top + step, bottom: shown.bottom),
              ),
            Expanded(
              child: TextButton(
                style: _style(context),
                onPressed: () =>
                    onShow((top: isOpen ? 0 : gap.count, bottom: 0)),
                child: Text(
                  isOpen ? 'Hide $lines' : 'Show $lines',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
            if (hasSteps && !gap.isLast)
              _step(
                context,
                Icons.keyboard_arrow_up,
                'Show $step more lines above the code below',
                (top: shown.top, bottom: shown.bottom + step),
              ),
          ],
        ),
      ),
    );
  }

  static ButtonStyle _style(BuildContext context) => TextButton.styleFrom(
    foregroundColor: context.colors.link,
    minimumSize: const Size(0, 40),
    padding: const EdgeInsets.symmetric(horizontal: 12),
    shape: const RoundedRectangleBorder(),
    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
    textStyle: const TextStyle(
      fontFamily: AppFonts.ui,
      fontSize: 13,
      fontWeight: FontWeight.w600,
    ),
  );

  Widget _step(
    BuildContext context,
    IconData icon,
    String tooltip,
    Shown shown,
  ) => Tooltip(
    message: tooltip,
    child: TextButton.icon(
      style: _style(context),
      onPressed: () => onShow(shown),
      icon: Icon(icon, size: 18),
      label: const Text('$step', semanticsLabel: ''),
    ),
  );
}

/// Tells that a file ends without a line break, which Git counts as a
/// difference.
class FileEndNote extends StatelessWidget implements PreferredSizeWidget {
  const FileEndNote(this.sides, {super.key});

  final Set<FileSide> sides;

  @override
  Size get preferredSize => const Size.fromHeight(24);

  @override
  Widget build(BuildContext context) => Container(
    height: preferredSize.height,
    color: context.colors.ground,
    alignment: Alignment.centerLeft,
    padding: const EdgeInsets.symmetric(horizontal: 12),
    child: Text(
      sides.length > 1
          ? 'No line break at the end of the file'
          : sides.contains(FileSide.old)
          ? 'The old file had no line break at its end'
          : 'The new file has no line break at its end',
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.4),
      style: TextStyle(fontSize: 12, color: context.colors.mutedInk),
    ),
  );
}
