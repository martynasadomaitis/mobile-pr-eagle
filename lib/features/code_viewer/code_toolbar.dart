import 'package:flutter/material.dart';

import '../../app/widgets/toolbar.dart';
import 'code_view.dart';

/// The toolbar above the code. It slides away while scrolling down.
class CodeToolbar extends StatelessWidget {
  const CodeToolbar({
    super.key,
    required this.title,
    required this.controller,
    this.subtitle,
    this.canZoom = true,
    this.actions = const [],
    this.lastAction,
    this.secondRow,
  });

  final String title;
  final Widget? subtitle;
  final CodeViewController controller;

  /// Whether there is code to zoom.
  final bool canZoom;

  /// Shown before the arrows.
  final List<Widget> actions;

  /// Shown after the arrows.
  final Widget? lastAction;
  final Widget? secondRow;

  @override
  Widget build(BuildContext context) => SlidingBar(
    changes: controller,
    isVisible: () => controller.toolbarVisible,
    child: Toolbar(
      title: title,
      subtitle: subtitle,
      shrinksTitle: true,
      secondRow: secondRow,
      actions: [
        // Comes and goes, so it must not move the other buttons.
        ListenableBuilder(
          listenable: controller,
          builder: (context, _) => controller.zoom == 1 || !canZoom
              ? const SizedBox.shrink()
              : ToolbarButton(
                  icon: Icons.youtube_searched_for,
                  tooltip: 'Reset zoom',
                  onPressed: controller.resetZoom,
                ),
        ),
        ...actions,
        ListenableBuilder(
          listenable: controller,
          builder: (context, _) => Row(
            children: [
              ToolbarButton(
                icon: Icons.arrow_upward,
                tooltip: 'Previous change',
                onPressed: controller.hasPreviousChange
                    ? controller.previousChange
                    : null,
              ),
              ToolbarButton(
                icon: Icons.arrow_downward,
                tooltip: 'Next change',
                onPressed: controller.hasNextChange
                    ? controller.nextChange
                    : null,
              ),
            ],
          ),
        ),
        ?lastAction,
      ],
    ),
  );
}
