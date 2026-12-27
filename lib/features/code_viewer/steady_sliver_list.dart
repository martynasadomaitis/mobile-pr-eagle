import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// A list that keeps what is on screen in its place when a row above that gets
/// another height, as when its image has loaded.
class SteadySliverList extends SliverList {
  SteadySliverList({
    super.key,
    required this.covered,
    required super.itemCount,
    required super.itemBuilder,
  }) : super.builder();

  /// How much of the top of the screen a bar covers.
  final double covered;

  @override
  RenderSliverList createRenderObject(BuildContext context) =>
      _RenderSteadyList(
        childManager: context as SliverMultiBoxAdaptorElement,
        covered: covered,
      );

  @override
  void updateRenderObject(
    BuildContext context,
    covariant RenderSliverList renderObject,
  ) => (renderObject as _RenderSteadyList).covered = covered;
}

class _RenderSteadyList extends RenderSliverList {
  _RenderSteadyList({required super.childManager, required this.covered});

  /// Needs no layout, because it does not move any row by itself.
  double covered;

  /// How far below the start of this list the bar ends. A list that grows
  /// upwards starts at its lowest row.
  double get _line {
    final SliverConstraints(
      :scrollOffset,
      :remainingPaintExtent,
      :viewportMainAxisExtent,
    ) = constraints;
    if (constraints.growthDirection == GrowthDirection.reverse) {
      return scrollOffset + remainingPaintExtent - covered;
    }
    final top = viewportMainAxisExtent - remainingPaintExtent;
    return scrollOffset + math.max(0, covered - top);
  }

  @override
  void performLayout() {
    // The rows up to the one at the line, with where they start and end.
    final rows = <(RenderBox, double, double)>[];
    final line = _line;
    for (var row = firstChild; row != null; row = childAfter(row)) {
      final start = childScrollOffset(row);
      if (start == null || !row.hasSize) continue;
      if (rows.isNotEmpty && start >= line) break;
      rows.add((row, start, start + row.size.height));
    }
    super.performLayout();
    if (rows.isEmpty || geometry!.scrollOffsetCorrection != null) return;
    for (final (row, start, end) in rows.reversed) {
      // A row that grew a lot can have pushed the next ones out of the list.
      if (row.parent != this) continue;
      final now = childScrollOffset(row);
      if (now == null) continue;
      final moved = row == rows.last.$1
          ? now - start
          : now + row.size.height - end;
      // Not beyond the start.
      final correction = constraints.growthDirection == GrowthDirection.reverse
          ? moved
          : math.max(moved, -constraints.scrollOffset);
      if (correction.abs() > precisionErrorTolerance) {
        geometry = SliverGeometry(scrollOffsetCorrection: correction);
      }
      return;
    }
  }
}
