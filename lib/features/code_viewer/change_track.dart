import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'code_colors.dart';
import 'code_document.dart';

/// A run of added or removed lines, as fractions of the whole file's height.
typedef TrackMark = ({double top, double bottom, LineKind kind});

/// The part of the file on screen, as fractions of the whole file's height.
typedef TrackWindow = ({double top, double bottom});

/// The vertical scrollbar. Its track shows where the changes are: removed lines
/// in the left lane in red, added lines in the right lane in green.
class ChangeTrack extends StatelessWidget {
  const ChangeTrack({
    super.key,
    required this.moved,
    required this.marks,
    required this.window,
    required this.onSeek,
    required this.onSeekEnd,
  });

  static const width = 14.0;

  /// Wider than the track, so a finger can drag it. Taps and long presses
  /// beside the track still reach the code.
  static const touchWidth = 28.0;

  /// Notifies when the code has moved.
  final Listenable moved;

  /// Read while painting, when the positions of all lines are up to date.
  final ValueGetter<List<TrackMark>> marks;
  final ValueGetter<TrackWindow> window;

  /// Called with the touched place as a fraction of the file's height.
  final ValueChanged<double> onSeek;
  final VoidCallback onSeekEnd;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      void seek(Offset at) =>
          onSeek((at.dy / constraints.maxHeight).clamp(0.0, 1.0));
      return GestureDetector(
        behavior: HitTestBehavior.translucent,
        excludeFromSemantics: true,
        onVerticalDragStart: (details) => seek(details.localPosition),
        onVerticalDragUpdate: (details) => seek(details.localPosition),
        onVerticalDragEnd: (_) => onSeekEnd(),
        onVerticalDragCancel: onSeekEnd,
        child: Align(
          alignment: Alignment.centerRight,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            excludeFromSemantics: true,
            onTapUp: (details) {
              seek(details.localPosition);
              onSeekEnd();
            },
            child: CustomPaint(
              size: Size(width, constraints.maxHeight),
              painter: _TrackPainter(moved, marks, window, context.codeColors),
            ),
          ),
        ),
      );
    },
  );
}

class _TrackPainter extends CustomPainter {
  _TrackPainter(Listenable moved, this.marks, this.window, this.colors)
    : super(repaint: moved);

  final ValueGetter<List<TrackMark>> marks;
  final ValueGetter<TrackWindow> window;
  final CodeColors colors;

  static const _shortestMark = 3.0;
  static const _shortestThumb = 32.0;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = colors.track;
    canvas.drawRect(Offset.zero & size, paint);

    for (final mark in marks()) {
      final top = mark.top * size.height;
      final height = math.max(
        _shortestMark,
        (mark.bottom - mark.top) * size.height,
      );
      final added = mark.kind == LineKind.added;
      paint.color = added ? colors.addedMark : colors.removedMark;
      canvas.drawRect(
        Rect.fromLTWH(
          added ? size.width / 2 + 0.5 : 2,
          math.min(top, size.height - height),
          size.width / 2 - 2.5,
          height,
        ),
        paint,
      );
    }

    final (:top, :bottom) = window();
    if (bottom - top >= 1) return;
    final height = math.max(_shortestThumb, (bottom - top) * size.height);
    // A long file's thumb is taller than its share, so spread what is left.
    final thumbTop = top / (1 - (bottom - top)) * (size.height - height);
    final thumb = RRect.fromRectAndRadius(
      Rect.fromLTWH(0, thumbTop, size.width, height).deflate(0.5),
      const Radius.circular(3),
    );
    canvas.drawRRect(thumb, paint..color = colors.app.ink.withAlpha(0x33));
    canvas.drawRRect(
      thumb,
      paint
        ..color = colors.app.ink.withAlpha(0x99)
        ..style = PaintingStyle.stroke,
    );
  }

  // Zooming moves the marks without scrolling.
  @override
  bool shouldRepaint(_TrackPainter oldDelegate) => true;
}
