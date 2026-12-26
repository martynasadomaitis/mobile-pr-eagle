import 'package:flutter/material.dart';

import '../theme.dart';

/// The eagle's head from the design, for a dark background.
class Eagle extends StatelessWidget {
  const Eagle({super.key, required this.size});

  final double size;

  @override
  Widget build(BuildContext context) =>
      CustomPaint(size: Size.square(size), painter: const _EaglePainter());
}

/// Drawn on a 24 by 24 grid.
class _EaglePainter extends CustomPainter {
  const _EaglePainter();

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 24);
    final paint = Paint()..color = AppColors.onBar;
    canvas.drawPath(
      Path()
        ..moveTo(3, 13)
        ..cubicTo(3, 7, 8, 3, 14, 4)
        ..relativeCubicTo(4, 0.6, 7, 4, 7, 8)
        ..relativeLineTo(-4, -1.5)
        ..relativeCubicTo(-1, 3, -3, 4, -3, 8.5)
        ..lineTo(6, 19)
        ..relativeCubicTo(-2, -1.5, -3, -3.5, -3, -6)
        ..close(),
      paint,
    );
    canvas.drawPath(
      Path()
        ..moveTo(16, 7.5)
        ..relativeCubicTo(3, 0.3, 5, 2.2, 5, 6)
        ..relativeLineTo(-4.5, -3)
        ..close(),
      paint..color = AppColors.beak,
    );
    canvas.drawCircle(
      const Offset(12.5, 8.5),
      1.2,
      paint..color = AppColors.onBright,
    );
  }

  @override
  bool shouldRepaint(_EaglePainter oldDelegate) => false;
}
