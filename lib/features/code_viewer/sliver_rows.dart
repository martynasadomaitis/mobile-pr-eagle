import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import 'code_rows.dart';

/// The rows from [first] on. [CodeRows] knows where each one is, so scrolling
/// is as fast at the end of a long file as at its start.
class SliverRows extends SliverMultiBoxAdaptorWidget {
  SliverRows({
    super.key,
    required this.rows,
    required this.first,
    required this.count,
    required this.lineHeight,
    required IndexedWidgetBuilder rowBuilder,
  }) : super(
         delegate: SliverChildBuilderDelegate(
           (context, i) => rowBuilder(context, first + i),
           childCount: count,
           addAutomaticKeepAlives: false,
         ),
       );

  final CodeRows rows;
  final int first;
  final int count;
  final double lineHeight;

  @override
  RenderSliverMultiBoxAdaptor createRenderObject(BuildContext context) =>
      _RenderSliverRows(
        childManager: context as SliverMultiBoxAdaptorElement,
        rows: rows,
        first: first,
        count: count,
        lineHeight: lineHeight,
      );

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) =>
      (renderObject as _RenderSliverRows).update(
        rows,
        first,
        count,
        lineHeight,
      );
}

class _RenderSliverRows extends RenderSliverFixedExtentBoxAdaptor {
  _RenderSliverRows({
    required super.childManager,
    required this._rows,
    required this._first,
    required this._count,
    required this._lineHeight,
  });

  CodeRows _rows;
  int _first;
  int _count;
  double _lineHeight;

  void update(CodeRows rows, int first, int count, double lineHeight) {
    if ((rows, first, count, lineHeight) ==
        (_rows, _first, _count, _lineHeight)) {
      return;
    }
    _rows = rows;
    _first = first;
    _count = count;
    _lineHeight = lineHeight;
    markNeedsLayout();
  }

  double _topOf(int index) =>
      (_rows.top(_first + index) - _rows.top(_first)) * _lineHeight;

  int _indexAt(double offset) =>
      (_rows.rowAt(_rows.top(_first) + offset / _lineHeight) - _first).clamp(
        0,
        _count,
      );

  @override
  double? get itemExtent => null;

  /// The layout asks for one row more than there are, so that one gets a height
  /// too.
  @override
  ItemExtentBuilder get itemExtentBuilder =>
      (index, _) =>
          index < _count ? _rows.height(_first + index) * _lineHeight : 0;

  @override
  double indexToLayoutOffset(double itemExtent, int index) =>
      _topOf(index.clamp(0, _count));

  @override
  int getMinChildIndexForScrollOffset(double offset, double itemExtent) =>
      _indexAt(offset);

  @override
  int getMaxChildIndexForScrollOffset(double offset, double itemExtent) =>
      _indexAt(offset);

  @override
  double computeMaxScrollOffset(
    SliverConstraints constraints,
    double itemExtent,
  ) => _topOf(_count);

  @override
  double estimateMaxScrollOffset(
    SliverConstraints constraints, {
    int? firstIndex,
    int? lastIndex,
    double? leadingScrollOffset,
    double? trailingScrollOffset,
  }) => _topOf(_count);
}
