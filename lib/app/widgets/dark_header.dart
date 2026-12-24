import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme.dart';

/// The dark area at the top of a screen, which reaches behind the status bar.
class DarkHeader extends StatelessWidget {
  const DarkHeader({super.key, required this.child});

  final Widget child;

  /// Whether to leave out parts of a header, as on a phone held sideways.
  static bool isCompact(BuildContext context) =>
      MediaQuery.sizeOf(context).height < 500;

  @override
  Widget build(BuildContext context) => AnnotatedRegion<SystemUiOverlayStyle>(
    value: SystemUiOverlayStyle.light,
    child: Material(
      color: AppColors.ink,
      textStyle: Theme.of(
        context,
      ).textTheme.bodyMedium!.copyWith(color: AppColors.surface),
      child: IconTheme.merge(
        data: const IconThemeData(color: AppColors.surface),
        child: SafeArea(bottom: false, child: child),
      ),
    ),
  );
}
