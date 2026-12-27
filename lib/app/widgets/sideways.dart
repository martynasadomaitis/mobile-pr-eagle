import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../theme.dart';

/// Always there when something is wider than the screen, to tell that it can
/// scroll sideways.
class SidewaysScrollbar extends StatelessWidget {
  const SidewaysScrollbar({
    super.key,
    required this.scroll,
    this.bottomInset = 0,
    required this.child,
  });

  final ScrollController scroll;

  /// The height of what covers the bottom of [child].
  final double bottomInset;
  final Widget child;

  @override
  Widget build(BuildContext context) => RawScrollbar(
    controller: scroll,
    thumbVisibility: true,
    interactive: false,
    thumbColor: context.colors.ink.withAlpha(0x80),
    radius: const Radius.circular(2),
    thickness: 4,
    crossAxisMargin: 2,
    mainAxisMargin: 2,
    padding: EdgeInsets.only(bottom: bottomInset),
    child: child,
  );
}

/// Stays in view at the width of the screen, while what is around it scrolls
/// sideways.
class StickyLeft extends StatelessWidget {
  const StickyLeft({
    super.key,
    required this.scroll,
    required this.width,
    required this.child,
  });

  final ScrollController scroll;
  final double width;
  final Widget child;

  @override
  Widget build(BuildContext context) => _InPlace(
    scroll: scroll,
    child: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(width: width, child: child),
    ),
  );
}

class _InPlace extends SingleChildRenderObjectWidget {
  const _InPlace({required this.scroll, required Widget super.child});

  final ScrollController scroll;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderInPlace(scroll);

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) =>
      (renderObject as _RenderInPlace).scroll = scroll;
}

/// Content that can be wider than its place. It moves with [scroll], together
/// with everything else that does, and tells how much does not fit.
class SidewaysPart extends SingleChildRenderObjectWidget {
  const SidewaysPart({
    super.key,
    required this.scroll,
    required this.onOverflow,
    required Widget super.child,
  });

  final ScrollController scroll;

  /// Called during layout with how much wider the content is than its place.
  final ValueChanged<double> onOverflow;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderSidewaysPart(scroll, onOverflow);

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) =>
      (renderObject as _RenderSidewaysPart)
        ..scroll = scroll
        ..onOverflow = onOverflow;
}

/// Content that is laid out at [contentWidth], of which only a part fits. It
/// moves with [scroll] and is as tall as it needs to be.
class SidewaysColumn extends SingleChildRenderObjectWidget {
  const SidewaysColumn({
    super.key,
    required this.scroll,
    required this.contentWidth,
    required Widget super.child,
  });

  final ScrollController scroll;
  final double contentWidth;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderSidewaysColumn(scroll, contentWidth);

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) =>
      (renderObject as _RenderSidewaysColumn)
        ..scroll = scroll
        ..contentWidth = contentWidth;
}

/// Draws its child at a distance that depends on a scroll position.
///
/// Reads the position when it paints. The layout can change it without telling
/// anyone, when the content gets narrower, so building with it is too early.
abstract class _RenderShifted extends RenderProxyBox {
  _RenderShifted(this._scroll);

  ScrollController _scroll;
  set scroll(ScrollController value) {
    if (value == _scroll) return;
    if (attached) _scroll.removeListener(_move);
    _scroll = value;
    if (attached) _scroll.addListener(_move);
    _move();
  }

  double get _x => _scroll.hasClients ? _scroll.offset : 0;
  Offset get _shift;

  void _move() {
    markNeedsPaint();
    markNeedsSemanticsUpdate();
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _scroll.addListener(_move);
  }

  @override
  void detach() {
    _scroll.removeListener(_move);
    super.detach();
  }

  @override
  void paint(PaintingContext context, Offset offset) =>
      context.paintChild(child!, offset + _shift);

  @override
  void applyPaintTransform(RenderBox child, Matrix4 transform) =>
      transform.translateByDouble(_shift.dx, _shift.dy, 0, 1);

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      result.addWithPaintOffset(
        offset: _shift,
        position: position,
        hitTest: (result, position) =>
            child!.hitTest(result, position: position),
      );
}

class _RenderInPlace extends _RenderShifted {
  _RenderInPlace(super.scroll);

  @override
  Offset get _shift => Offset(_x, 0);
}

/// Hides what is outside its own place.
abstract class _RenderCut extends _RenderShifted {
  _RenderCut(super.scroll);

  @override
  void paint(PaintingContext context, Offset offset) =>
      layer = context.pushClipRect(
        needsCompositing,
        offset,
        Offset.zero & size,
        super.paint,
        oldLayer: layer as ClipRectLayer?,
      );

  @override
  Rect describeApproximatePaintClip(RenderObject child) => Offset.zero & size;
}

class _RenderSidewaysPart extends _RenderCut {
  _RenderSidewaysPart(super.scroll, this.onOverflow);

  ValueChanged<double> onOverflow;

  @override
  Offset get _shift => Offset(-_x, (size.height - child!.size.height) / 2);

  @override
  void performLayout() {
    child!.layout(
      BoxConstraints(maxHeight: constraints.maxHeight),
      parentUsesSize: true,
    );
    size = constraints.biggest;
    onOverflow(child!.size.width - size.width);
  }
}

class _RenderSidewaysColumn extends _RenderCut {
  _RenderSidewaysColumn(super.scroll, this._contentWidth);

  double _contentWidth;
  set contentWidth(double value) {
    if (value == _contentWidth) return;
    _contentWidth = value;
    markNeedsLayout();
  }

  @override
  Offset get _shift => Offset(-_x, 0);

  @override
  void performLayout() {
    child!.layout(
      BoxConstraints.tightFor(width: _contentWidth),
      parentUsesSize: true,
    );
    size = constraints.constrain(
      Size(constraints.maxWidth, child!.size.height),
    );
  }
}
