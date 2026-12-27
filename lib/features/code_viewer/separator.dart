import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';

/// Moves the border between the old and the new version when dragged across it.
/// Other touches still reach what lies below.
class Separator extends StatefulWidget {
  const Separator({
    super.key,
    this.axis = Axis.horizontal,
    required this.position,
    required this.onDrag,
    required this.onDragEnd,
  });

  static const touchWidth = 48.0;

  /// The middle is hard to hit by hand, so a [split] this close becomes it.
  static double settle(double split) =>
      (split - 0.5).abs() < 0.02 ? 0.5 : split;

  /// The direction in which it moves.
  final Axis axis;
  final double position;

  /// Called with the new [position].
  final ValueChanged<double> onDrag;
  final VoidCallback onDragEnd;

  @override
  State<Separator> createState() => _SeparatorState();
}

class _SeparatorState extends State<Separator> {
  /// How far the finger is from the separator. Null when it is not dragged.
  double? _distance;

  double _along(Offset finger) =>
      widget.axis == Axis.horizontal ? finger.dx : finger.dy;

  void _start(DragStartDetails details) =>
      _distance = _along(details.globalPosition) - widget.position;

  void _update(DragUpdateDetails details) =>
      widget.onDrag(_along(details.globalPosition) - _distance!);

  void _end() {
    if (_distance == null) return;
    _distance = null;
    widget.onDragEnd();
  }

  @override
  Widget build(BuildContext context) {
    final isSideways = widget.axis == Axis.horizontal;
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      excludeFromSemantics: true,
      // Follows the finger from where it went down.
      dragStartBehavior: DragStartBehavior.down,
      onHorizontalDragStart: isSideways ? _start : null,
      onHorizontalDragUpdate: isSideways ? _update : null,
      onHorizontalDragEnd: isSideways ? (_) => _end() : null,
      onHorizontalDragCancel: isSideways ? _end : null,
      onVerticalDragStart: isSideways ? null : _start,
      onVerticalDragUpdate: isSideways ? null : _update,
      onVerticalDragEnd: isSideways ? null : (_) => _end(),
      onVerticalDragCancel: isSideways ? null : _end,
    );
  }
}
