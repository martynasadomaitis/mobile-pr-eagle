import 'package:flutter/material.dart';

import '../theme.dart';

/// A button for something that changes a pull request.
class ActionButton extends StatelessWidget {
  const ActionButton(
    this.label, {
    super.key,
    required this.onPressed,
    this.color = AppColors.beak,
    this.isFilled = true,
    this.isBusy = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final Color color;

  /// Whether to have [color] behind the label, and not only around it.
  final bool isFilled;

  /// Shows that its request is on its way, and does not react.
  final bool isBusy;

  @override
  Widget build(BuildContext context) {
    final foreground = !isFilled
        ? color
        : color == AppColors.beak
        ? AppColors.onBright
        : context.colors.surface;
    return TextButton(
      onPressed: isBusy ? null : onPressed,
      style: TextButton.styleFrom(
        foregroundColor: foreground,
        disabledForegroundColor: isBusy ? foreground : context.colors.mutedInk,
        backgroundColor: isFilled ? color : null,
        disabledBackgroundColor: isBusy
            ? (isFilled ? color : null)
            : context.colors.divider,
        side: isFilled ? null : BorderSide(color: color, width: 1.5),
        minimumSize: const Size(0, 44),
        padding: const EdgeInsets.symmetric(horizontal: 8),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        textStyle: const TextStyle(
          fontFamily: AppFonts.ui,
          fontSize: 16,
          fontWeight: FontWeight.w600,
        ),
      ),
      child: isBusy
          ? SizedBox.square(
              dimension: 20,
              child: CircularProgressIndicator(
                strokeWidth: 2.5,
                color: foreground,
                semanticsLabel: label,
              ),
            )
          : FittedBox(fit: BoxFit.scaleDown, child: Text(label, maxLines: 1)),
    );
  }
}
