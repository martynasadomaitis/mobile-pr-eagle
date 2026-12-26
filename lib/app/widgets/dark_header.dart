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
    value: context.phoneBars,
    child: Material(
      color: context.colors.bar,
      textStyle: Theme.of(
        context,
      ).textTheme.bodyMedium!.copyWith(color: AppColors.onBar),
      child: IconTheme.merge(
        data: const IconThemeData(color: AppColors.onBar),
        child: SafeArea(bottom: false, child: child),
      ),
    ),
  );
}
