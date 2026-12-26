import 'package:flutter/material.dart';

import '../theme.dart';

/// The eagle's face from the app icon. For a dark background.
class Eagle extends StatelessWidget {
  const Eagle({super.key, required this.size});

  final double size;

  @override
  Widget build(BuildContext context) => ClipOval(
    child: CustomPaint(size: Size.square(size), painter: const EaglePainter()),
  );
}

/// A part of the eagle. Its [path] is written as in SVG, with only the commands
/// M, L, C and Z. It is filled, unless it has the width of a [stroke].
typedef EagleShape = ({String path, Color color, double? stroke});

/// Fills the whole square. Android can cut it to any shape around the middle.
class EaglePainter extends CustomPainter {
  const EaglePainter();

  /// The shapes are on the grid of 108 of an Android icon, of which the 72 in
  /// the middle show.
  static const grid = 108.0;
  static const shown = 72.0;

  static const beak =
      'M58,41 C69,35 81,38.5 85.5,49 C88.5,58 85,68 78,77 '
      'C78.5,70 75,66 69,65.5 C66,65.3 63,66 60,67 Z';
  static const head =
      'M0,108 L0,40 C6,27 24,20 40,21 C55,22 65,29 69,40 C64,47 63,55 64,63 '
      'L58,70 L60,76 L52,82 L54,89 L45,108 Z';
  static const eye =
      'M36.5,53 C36.5,46.65 41.65,41.5 48,41.5 '
      'C54.35,41.5 59.5,46.65 59.5,53 '
      'C59.5,59.35 54.35,64.5 48,64.5 '
      'C41.65,64.5 36.5,59.35 36.5,53 Z';
  static const iris =
      'M38.32,53 C38.32,47.65 42.65,43.32 48,43.32 '
      'C53.35,43.32 57.68,47.65 57.68,53 '
      'C57.68,58.35 53.35,62.68 48,62.68 '
      'C42.65,62.68 38.32,58.35 38.32,53 Z';
  static const pupil =
      'M43.16,53 C43.16,49.99 45.6,47.55 48.61,47.55 '
      'C51.61,47.55 54.05,49.99 54.05,53 '
      'C54.05,56.01 51.61,58.45 48.61,58.45 '
      'C45.6,58.45 43.16,56.01 43.16,53 Z';
  static const glint =
      'M48.97,51.06 C48.97,50.09 49.75,49.31 50.72,49.31 '
      'C51.69,49.31 52.48,50.09 52.48,51.06 '
      'C52.48,52.03 51.69,52.82 50.72,52.82 '
      'C49.75,52.82 48.97,52.03 48.97,51.06 Z';
  static const brow =
      'M71,49 C57,36 40,29.5 21,31.5 C25,35.5 30,36.5 34,37.5 '
      'C45,39.5 55,45.5 63,55 Z';

  static const shapes = <EagleShape>[
    (path: beak, color: AppColors.beak, stroke: null),
    (path: 'M74,50 L78,52', color: AppColors.onBright, stroke: 2.2),
    (path: head, color: AppColors.onBar, stroke: null),
    (path: eye, color: AppColors.onBright, stroke: null),
    (path: iris, color: AppColors.beak, stroke: null),
    (path: pupil, color: AppColors.onBright, stroke: null),
    (path: glint, color: AppColors.onBar, stroke: null),
    (path: brow, color: AppColors.onBright, stroke: null),
  ];

  static final _part = RegExp(r'([MLCZ])([^MLCZ]*)');
  static final _paths = [for (final shape in shapes) _parse(shape.path)];

  static Path _parse(String text) {
    final path = Path();
    for (final part in _part.allMatches(text)) {
      final n = [
        for (final number in part[2]!.trim().split(RegExp('[ ,]+')))
          if (number.isNotEmpty) double.parse(number),
      ];
      switch (part[1]) {
        case 'M':
          path.moveTo(n[0], n[1]);
        case 'L':
          path.lineTo(n[0], n[1]);
        case 'C':
          path.cubicTo(n[0], n[1], n[2], n[3], n[4], n[5]);
        default:
          path.close();
      }
    }
    return path;
  }

  @override
  void paint(Canvas canvas, Size size) {
    canvas
      ..save()
      ..clipRect(Offset.zero & size)
      ..scale(size.width / shown)
      ..translate((shown - grid) / 2, (shown - grid) / 2);
    for (final (index, shape) in shapes.indexed) {
      final paint = Paint()..color = shape.color;
      if (shape.stroke case final width?) {
        paint
          ..style = PaintingStyle.stroke
          ..strokeWidth = width
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round;
      }
      canvas.drawPath(_paths[index], paint);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(EaglePainter oldDelegate) => false;
}
