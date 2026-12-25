import 'dart:math' as math;

/// How far to scroll so that something between [top] and [bottom] is in the
/// free part of the view, between [from] and [to]. When it does not fit, its
/// start shows.
double scrollToShow(
  double top,
  double bottom, {
  required double from,
  required double to,
}) => math.min(math.max(0, bottom - to), top - from);
