import 'package:flutter/widgets.dart';

/// Two texts at the ends of a line, or below each other when they do not fit.
class Ends extends StatelessWidget {
  const Ends(this.left, this.right, {super.key});

  final Widget left;
  final Widget right;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: double.infinity,
    child: Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 12,
      runSpacing: 4,
      children: [left, right],
    ),
  );
}
