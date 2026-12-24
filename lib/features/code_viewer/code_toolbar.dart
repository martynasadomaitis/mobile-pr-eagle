import 'package:flutter/material.dart';

import '../../app/theme.dart';
import 'code_view.dart';

/// A compact bar above the code. It slides away while scrolling down.
class CodeToolbar extends StatelessWidget {
  const CodeToolbar({super.key, required this.title, required this.controller});

  static const height = 40.0;

  final String title;
  final CodeViewController controller;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: controller,
    builder: (context, _) => ExcludeSemantics(
      excluding: !controller.toolbarVisible,
      child: IgnorePointer(
        ignoring: !controller.toolbarVisible,
        child: AnimatedSlide(
          offset: Offset(0, controller.toolbarVisible ? 0 : -1),
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOut,
          child: Material(
            color: AppColors.ink,
            child: SizedBox(
              height: height,
              child: Row(
                children: [
                  if (Navigator.canPop(context))
                    _ToolbarButton(
                      icon: Icons.arrow_back,
                      tooltip: 'Back',
                      onPressed: () => Navigator.maybePop(context),
                    )
                  else
                    const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        color: AppColors.surface,
                      ),
                    ),
                  ),
                  if (controller.zoom != 1)
                    _ToolbarButton(
                      icon: Icons.youtube_searched_for,
                      tooltip: 'Reset zoom',
                      onPressed: controller.resetZoom,
                    ),
                  _ToolbarButton(
                    icon: Icons.arrow_upward,
                    tooltip: 'Previous change',
                    onPressed: controller.hasPreviousChange
                        ? controller.previousChange
                        : null,
                  ),
                  _ToolbarButton(
                    icon: Icons.arrow_downward,
                    tooltip: 'Next change',
                    onPressed: controller.hasNextChange
                        ? controller.nextChange
                        : null,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

class _ToolbarButton extends StatelessWidget {
  const _ToolbarButton({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => IconButton(
    icon: Icon(icon, size: 21),
    tooltip: tooltip,
    onPressed: onPressed,
    color: AppColors.surface,
    disabledColor: AppColors.surface.withAlpha(0x59),
    padding: EdgeInsets.zero,
    constraints: const BoxConstraints.tightFor(
      width: 46,
      height: CodeToolbar.height,
    ),
    style: const ButtonStyle(tapTargetSize: MaterialTapTargetSize.shrinkWrap),
  );
}
