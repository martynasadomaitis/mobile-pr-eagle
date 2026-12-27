import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme.dart';
import '../../app/widgets/markdown_text.dart';
import '../../app/widgets/sideways.dart';
import '../../app/widgets/toolbar.dart';
import '../../core/markdown.dart';
import '../../core/models.dart';
import '../../git_providers/providers.dart';
import 'both_versions.dart';
import 'code_colors.dart';
import 'code_view.dart';
import 'document_image.dart';
import 'file_versions.dart';
import 'separator.dart';
import 'steady_sliver_list.dart';
import 'viewer_settings.dart';

/// A Markdown file as it looks to its readers, before and after the change. On
/// a phone held sideways both are beside each other, with a separator that can
/// be dragged. Otherwise the old version
/// of whatever changed is above the new one.
class MarkdownComparison extends ConsumerWidget {
  const MarkdownComparison(
    this.version, {
    super.key,
    required this.controller,
    required this.topInset,
    required this.bottomInset,
  });

  final FileVersion version;
  final CodeViewController controller;

  /// Empty space for the bars that cover the document.
  final double topInset;
  final double bottomInset;

  @override
  Widget build(BuildContext context, WidgetRef ref) => BothVersions(
    version,
    (file) => documentProvider(file),
    whenTooLarge: 'This document is too large to preview.',
    builder: (_, versions) => _Comparison(
      old: versions[FileSide.old],
      now: versions[FileSide.now],
      images: DocumentImages(
        version,
        ref.watch(changedFilesProvider(version.revision.id)).value ?? const [],
      ),
      controller: controller,
      topInset: topInset,
      bottomInset: bottomInset,
    ),
  );
}

/// One or two blocks that are beside each other. [pair] is where they are in
/// the comparison.
typedef _Row = ({
  MarkdownBlock? old,
  MarkdownBlock? now,
  bool isChanged,
  int pair,
});

class _Comparison extends ConsumerStatefulWidget {
  const _Comparison({
    required this.old,
    required this.now,
    required this.images,
    required this.controller,
    required this.topInset,
    required this.bottomInset,
  });

  /// Null for a version that does not exist.
  final List<MarkdownBlock>? old;
  final List<MarkdownBlock>? now;
  final DocumentImages images;
  final CodeViewController controller;
  final double topInset;
  final double bottomInset;

  @override
  ConsumerState<_Comparison> createState() => _ComparisonState();
}

class _ComparisonState extends ConsumerState<_Comparison>
    with SingleTickerProviderStateMixin
    implements ViewedChanges {
  /// Between the toolbar and the row that an arrow leads to.
  static const _gap = 12.0;
  static const _moveTime = Duration(milliseconds: 250);

  late List<BlockPair> _pairs;
  bool _isWide = false;
  List<_Row> _rows = const [];

  /// The first and the last row of every change.
  List<(int, int)> _changes = const [];

  /// The row at scroll offset 0, unless it is the first one, which has the room
  /// for the toolbar above it. The heights of rows are not known before they
  /// show, so an arrow to a far row starts the list there.
  int _start = 0;
  final _room = GlobalKey();

  /// New ones for every [_start], because a list would build all the rows
  /// between the old place and the new one.
  var _above = GlobalKey();
  var _below = GlobalKey();
  final _area = GlobalKey();

  late final _scroll = ScrollController(
    initialScrollOffset: _start == 0 ? 0 : -_line,
  );

  /// The old and the new side each scroll sideways on their own, when the
  /// separator leaves too little room for them.
  final _sideScrolls = {
    for (final side in FileSide.values) side: ScrollController(),
  };

  /// The share of the old side while the separator is dragged.
  double? _dragged;

  /// Where the arrows have led, until the reader scrolls.
  int? _current;
  int? _flashed;
  late final AnimationController _flash;
  final _barScroll = BarScroll();
  bool _hasStarted = false;
  ScrollDirection _direction = ScrollDirection.idle;

  double get _line => widget.topInset + _gap;

  /// The [_line] of what is on screen, also while the phone turns.
  late double _shownLine = _line;
  bool get _hasBoth => widget.old != null && widget.now != null;

  @override
  void initState() {
    super.initState();
    _flash = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
      value: 1,
      // It tells something, so it also shows where animations are turned off.
      animationBehavior: AnimationBehavior.preserve,
    );
    _compare();
    widget.controller.attach(this);
    _updateLater();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final size = MediaQuery.sizeOf(context);
    final isWide = _hasBoth && size.width > size.height;
    if (isWide == _isWide && _hasStarted) return;
    _isWide = isWide;
    // Keeps the block at the top there.
    final pair = _hasStarted ? _place : widget.controller.documentPlace;
    _hasStarted = true;
    _arrange();
    _startAt(
      pair == null
          ? 0
          : math.max(0, _rows.indexWhere((row) => row.pair >= pair)),
    );
    _updateLater();
  }

  @override
  void didUpdateWidget(_Comparison old) {
    super.didUpdateWidget(old);
    if (old.controller != widget.controller) {
      old.controller.detach(this);
      widget.controller.attach(this);
    }
    if (old.old != widget.old ||
        old.now != widget.now ||
        old.images != widget.images) {
      _compare();
      _startAt(0);
    } else if (_start > 0 && _scroll.hasClients) {
      _scroll.position.correctBy(old.topInset - widget.topInset);
    }
    _updateLater();
  }

  @override
  void dispose() {
    widget.controller.detach(this);
    _scroll.dispose();
    for (final scroll in _sideScrolls.values) {
      scroll.dispose();
    }
    _flash.dispose();
    super.dispose();
  }

  void _compare() {
    final old = widget.old, now = widget.now;
    _pairs = old != null && now != null
        ? compareBlocks(old, now, imageOf: widget.images.identityOf)
        // There is nothing to compare, so nothing is marked.
        : [
            for (final block in old ?? now ?? const <MarkdownBlock>[])
              (old: null, now: block, isChanged: false),
          ];
    _arrange();
  }

  void _arrange() {
    _rows = [];
    _changes = [];
    var index = 0;
    while (index < _pairs.length) {
      final pair = _pairs[index];
      if (!pair.isChanged) {
        _rows.add((
          old: _isWide ? pair.old : null,
          now: pair.now,
          isChanged: false,
          pair: index++,
        ));
        continue;
      }
      final first = _rows.length;
      final added = <_Row>[];
      for (; index < _pairs.length && _pairs[index].isChanged; index++) {
        final (:old, :now, isChanged: _) = _pairs[index];
        if (_isWide) {
          _rows.add((old: old, now: now, isChanged: true, pair: index));
          continue;
        }
        if (old != null) {
          _rows.add((old: old, now: null, isChanged: true, pair: index));
        }
        if (now != null) {
          added.add((old: null, now: now, isChanged: true, pair: index));
        }
      }
      _rows.addAll(added);
      _changes.add((first, _rows.length - 1));
    }
    _start = 0;
    _current = _flashed = null;
  }

  /// Shows [row] just below the toolbar, before the next layout.
  void _startAt(int row) {
    _start = row;
    _above = GlobalKey();
    _below = GlobalKey();
    if (_scroll.hasClients) {
      _scroll.position.correctPixels(row == 0 ? 0 : -_line);
    }
  }

  /// Shows the end just above the lower edge. Nothing else keeps a list from
  /// ending higher that starts close to its end.
  void _fillEnd() {
    final bottom = _built()
        .where((built) => built.$1 == _rows.length - 1)
        .firstOrNull
        ?.$3;
    final free = _scroll.position.viewportDimension - widget.bottomInset - _gap;
    final start = math.max(0, _rows.length - 60);
    if (_start <= start || bottom == null || bottom > free - 1) return;
    // These fill more than a screen. Their heights are known after the layout,
    // which then finds the end.
    setState(() => _startAt(start));
    _scroll.position.correctPixels(1000000);
  }

  /// The top of a row that is built, from the top of the view.
  double? _topOf(int row) {
    for (final (index, top, _) in _built()) {
      if (index == row) return top;
    }
    return null;
  }

  /// The rows on screen and a few around them, with their top and bottom.
  Iterable<(int, double, double)> _built() sync* {
    final area = _area.currentContext?.findRenderObject();
    for (final key in [_above, _below]) {
      final list = key.currentContext?.findRenderObject();
      if (list is! RenderSliverMultiBoxAdaptor) continue;
      var child = list.firstChild;
      for (; child != null; child = list.childAfter(child)) {
        final index = list.indexOf(child);
        final top = child.localToGlobal(Offset.zero, ancestor: area).dy;
        yield (
          key == _above ? _start - 1 - index : _start + index,
          top,
          top + child.size.height,
        );
      }
    }
  }

  /// The first row that is not completely behind the toolbar.
  ({int row, double top})? _top() {
    ({int row, double top})? first;
    for (final (row, top, bottom) in _built()) {
      if (bottom > _shownLine + 1 && (first == null || row < first.row)) {
        first = (row: row, top: top);
      }
    }
    return first;
  }

  /// The first pair on screen, or null at the start of the document.
  int? get _place {
    // An empty document has nothing to scroll.
    if (!_scroll.hasClients) return null;
    final position = _scroll.position;
    if (position.pixels <= position.minScrollExtent) return null;
    final top = _top();
    return top == null ? null : _rows[top.row].pair;
  }

  // --- Changes

  int? _changeFrom(int step) {
    int? there;
    if (_current case final current?) {
      there = current + step;
    } else if (_top() case (:final row, :final top)) {
      there = step > 0
          ? _changes.indexWhere(
              (rows) => rows.$1 > row || rows.$1 == row && top > _line + 1,
            )
          : _changes.lastIndexWhere(
              (rows) => rows.$1 < row || rows.$1 == row && top < _line - 1,
            );
    }
    return there == null || there < 0 || there >= _changes.length
        ? null
        : there;
  }

  @override
  void goToChange(int step) {
    final change = _changeFrom(step);
    if (change == null) return;
    final row = _changes[change].$1;
    final top = _topOf(row);
    setState(() {
      _current = _flashed = change;
      if (top == null) {
        // Stops any movement.
        _scroll.jumpTo(_scroll.offset);
        _startAt(row);
      }
    });
    _flash.forward(from: 0);
    if (top != null) {
      final position = _scroll.position;
      _scroll.animateTo(
        (position.pixels + top - _line).clamp(
          position.minScrollExtent,
          position.maxScrollExtent,
        ),
        duration: _moveTime,
        curve: Curves.easeOut,
      );
    }
    for (final scroll in _sideScrolls.values) {
      if (!scroll.hasClients) continue;
      scroll.animateTo(0, duration: _moveTime, curve: Curves.easeOut);
    }
    _updateLater();
  }

  /// Only code can be zoomed.
  @override
  void resetZoom() {}

  // --- Separator between the old and the new side

  void _dragTo(double split) => setState(() {
    if (_dragged == null) _holdPlace();
    _dragged = split.clamp(CodeView.minSplit, CodeView.maxSplit);
    _updateLater();
  });

  void _endDrag() {
    final dragged = _dragged;
    if (dragged == null) return;
    final split = Separator.settle(dragged);
    unawaited(ref.read(splitProvider.notifier).choose(split));
    setState(() => _dragged = null);
    _updateLater();
  }

  /// Starts the list at the row at the top, which then stays there while the
  /// rows get other heights.
  void _holdPlace() {
    final position = _scroll.position;
    // Stops any movement.
    position.jumpTo(position.pixels);
    final top = _top();
    if (top == null || position.pixels <= position.minScrollExtent) return;
    if (top.row == _start || top.row == 0) return;
    _startAt(top.row);
    position.correctPixels(-top.top);
  }

  // --- Bars

  void _updateLater() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (!mounted || !_scroll.hasClients) return;
    final position = _scroll.position;
    if (position.pixels > position.maxScrollExtent) {
      position.jumpTo(position.maxScrollExtent);
      return _updateLater();
    }
    _fillEnd();
    _updateBars();
  });

  void _updateBars() {
    final position = _scroll.position;
    if (!position.hasContentDimensions) return;
    widget.controller.documentPlace = _place;
    widget.controller.update(
      toolbarVisible: _barScroll.showsBars(
        nowShown: widget.controller.toolbarVisible,
        offset: position.pixels,
        start: position.minScrollExtent + widget.topInset,
        end: position.maxScrollExtent,
        byReader: _direction != ScrollDirection.idle,
      ),
      hasPreviousChange: _changeFrom(-1) != null,
      hasNextChange: _changeFrom(1) != null,
    );
  }

  bool _onScroll(ScrollNotification notification) {
    // Wide tables and code scroll sideways.
    if (notification.metrics.axis != Axis.vertical) return false;
    if (notification is UserScrollNotification) {
      _direction = notification.direction;
      if (_direction != ScrollDirection.idle) _current = null;
    }
    // The layout can end a scroll. It is too late then to build the bars.
    SchedulerBinding.instance.schedulerPhase ==
            SchedulerPhase.persistentCallbacks
        ? _updateLater()
        : _updateBars();
    return false;
  }

  @override
  Widget build(BuildContext context) {
    _shownLine = _line;
    if (_rows.isEmpty) {
      return Center(
        child: Text(
          'This file is empty.',
          style: TextStyle(fontSize: 16, color: context.colors.mutedInk),
        ),
      );
    }
    return NotificationListener<ScrollMetricsNotification>(
      onNotification: (notification) {
        // An image has loaded, for example.
        if (notification.metrics.axis == Axis.vertical) _updateLater();
        return false;
      },
      child: NotificationListener<ScrollNotification>(
        onNotification: _onScroll,
        child: SelectionArea(
          child: _Copied(
            isBlock: false,
            child: _isWide ? _buildSides() : _buildRows(),
          ),
        ),
      ),
    );
  }

  Widget _buildSides() {
    final double split = _dragged ?? ref.watch(splitProvider);
    return LayoutBuilder(
      builder: (context, box) {
        final width = box.maxWidth;
        final left = width * split;
        final widths = {FileSide.old: left, FileSide.now: width - left};
        final widest = math.max(left, width - left);
        return Stack(
          fit: StackFit.expand,
          children: [
            _LowestFirst(
              children: [
                _buildRows(widths: widths),
                // Empty areas that take the drags. The rows move with them.
                for (final MapEntry(key: side, value: scroll)
                    in _sideScrolls.entries)
                  Positioned(
                    top: 0,
                    bottom: 0,
                    left: side == FileSide.old ? 0 : left,
                    width: widths[side],
                    child: ExcludeSemantics(
                      child: SidewaysScrollbar(
                        scroll: scroll,
                        bottomInset: widget.bottomInset,
                        child: SingleChildScrollView(
                          controller: scroll,
                          scrollDirection: Axis.horizontal,
                          child: SizedBox(width: widest),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            Positioned(
              top: 0,
              bottom: 0,
              left: left - Separator.touchWidth / 2,
              width: Separator.touchWidth,
              child: Separator(
                position: left,
                onDrag: (position) => _dragTo(position / width),
                onDragEnd: _endDrag,
              ),
            ),
          ],
        );
      },
    );
  }

  /// All rows. The two sides have [widths] when they are beside each other.
  Widget _buildRows({Map<FileSide, double>? widths}) => CustomScrollView(
    key: _area,
    controller: _scroll,
    physics: const _StaysInside(),
    center: _start == 0 ? _room : _below,
    slivers: [
      SliverToBoxAdapter(
        key: _room,
        child: SizedBox(height: _line),
      ),
      SteadySliverList(
        key: _above,
        covered: widget.topInset,
        itemCount: _start,
        itemBuilder: (_, index) => _buildRow(_start - 1 - index, widths),
      ),
      SteadySliverList(
        key: _below,
        covered: widget.topInset,
        itemCount: _rows.length - _start,
        itemBuilder: (_, index) => _buildRow(_start + index, widths),
      ),
      SliverToBoxAdapter(child: SizedBox(height: widget.bottomInset + _gap)),
    ],
  );

  Widget _buildRow(int index, Map<FileSide, double>? widths) {
    final row = _rows[index];
    final flashed = _flashed == null ? null : _changes[_flashed!];
    return CustomPaint(
      painter: _RowGround(
        colors: context.codeColors,
        old: row.isChanged && row.old != null,
        now: row.isChanged && row.now != null,
        middle: widths?[FileSide.old],
        flash: flashed != null && index >= flashed.$1 && index <= flashed.$2
            ? _flash
            : null,
      ),
      child: widths != null
          ? Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final MapEntry(key: side, value: width) in widths.entries)
                  SizedBox(
                    width: width,
                    // The wider side decides where text wraps. In the narrower
                    // one, rows would get so tall that little fits a screen.
                    child: SidewaysColumn(
                      scroll: _sideScrolls[side]!,
                      contentWidth: widths.values.reduce(math.max),
                      child: _buildBlock(row, side),
                    ),
                  ),
              ],
            )
          : _buildBlock(row, row.old == null ? FileSide.now : FileSide.old),
    );
  }

  Widget _buildBlock(_Row row, FileSide side) {
    final isOld = side == FileSide.old;
    final block = isOld ? row.old : row.now;
    if (block == null) return const SizedBox();
    final text = Padding(
      padding: EdgeInsets.symmetric(
        horizontal: 14,
        vertical: block.isItem ? 3 : 7,
      ),
      child: _Copied(
        isBlock: true,
        child: MarkdownText.parsed(
          block.nodes,
          color: row.isChanged && isOld ? context.codeColors.removedText : null,
          imageBuilder: (source, description) => DocumentImageView(
            // A deleted document has only old images.
            widget.images.find(
              source,
              widget.now == null ? FileSide.old : side,
            ),
            description: description,
          ),
        ),
      ),
    );
    return row.isChanged
        ? Semantics(
            container: true,
            label: isOld ? 'Removed:' : 'Added:',
            child: text,
          )
        : text;
  }
}

/// Children on top of each other that all get the touches, from the lowest to
/// the highest. A wide table therefore moves before the side that it is on.
class _LowestFirst extends Stack {
  const _LowestFirst({super.children}) : super(fit: StackFit.expand);

  @override
  RenderStack createRenderObject(BuildContext context) => _RenderLowestFirst(
    alignment: alignment,
    textDirection: Directionality.maybeOf(context),
    fit: fit,
  );
}

class _RenderLowestFirst extends RenderStack {
  _RenderLowestFirst({super.alignment, super.textDirection, super.fit});

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) {
    var isHit = false;
    for (var child = firstChild; child != null; child = childAfter(child)) {
      final touched = child;
      isHit |= result.addWithPaintOffset(
        offset: (touched.parentData! as StackParentData).offset,
        position: position,
        hitTest: (result, position) =>
            touched.hitTest(result, position: position),
      );
    }
    return isHit;
  }
}

/// Never shows anything beyond the end, not even for a moment after a jump.
class _StaysInside extends ScrollPhysics {
  const _StaysInside({super.parent});

  @override
  _StaysInside applyTo(ScrollPhysics? ancestor) =>
      _StaysInside(parent: buildParent(ancestor));

  @override
  double adjustPositionForNewDimensions({
    required ScrollMetrics oldPosition,
    required ScrollMetrics newPosition,
    required bool isScrolling,
    required double velocity,
  }) => math.min(
    newPosition.maxScrollExtent,
    super.adjustPositionForNewDimensions(
      oldPosition: oldPosition,
      newPosition: newPosition,
      isScrolling: isScrolling,
      velocity: velocity,
    ),
  );
}

/// Puts an empty line between the copied text of blocks, and none after the
/// last one.
class _Copied extends StatefulWidget {
  const _Copied({required this.isBlock, required this.child});

  /// Whether [child] is one block, or else all of them.
  final bool isBlock;
  final Widget child;

  @override
  State<_Copied> createState() => _CopiedState();
}

class _CopiedState extends State<_Copied> {
  late final _delegate = _CopiedText(isBlock: widget.isBlock);

  @override
  void dispose() {
    _delegate.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      SelectionContainer(delegate: _delegate, child: widget.child);
}

class _CopiedText extends StaticSelectionContainerDelegate {
  _CopiedText({required this.isBlock});

  final bool isBlock;

  @override
  SelectedContent? getSelectedContent() {
    final text = super.getSelectedContent()?.plainText;
    if (text == null) return null;
    return SelectedContent(plainText: isBlock ? '$text\n\n' : text.trimRight());
  }
}

/// Red behind an old block and green behind a new one, with a stronger mark at
/// the left, as in code.
class _RowGround extends CustomPainter {
  _RowGround({
    required this.colors,
    required this.old,
    required this.now,
    required this.middle,
    required this.flash,
  }) : super(repaint: flash);

  final CodeColors colors;

  /// Whether each version has something that the other one does not.
  final bool old;
  final bool now;

  /// Between the two sides, if they are beside each other.
  final double? middle;

  /// From 0 to 1 while the row lights up and fades.
  final Animation<double>? flash;

  static const _fade = Interval(0.4, 1, curve: Curves.easeOut);

  @override
  void paint(Canvas canvas, Size size) {
    final light = flash == null ? 0.0 : 1 - _fade.transform(flash!.value);
    void fill(double left, double right, Color ground, Color mark) {
      canvas
        ..drawRect(
          Rect.fromLTRB(left, 0, right, size.height),
          Paint()
            ..color = Color.lerp(ground, AppColors.beak, colors.flash * light)!,
        )
        ..drawRect(
          Rect.fromLTWH(left, 0, 4, size.height),
          Paint()..color = mark,
        );
    }

    final middle = this.middle;
    if (old) {
      fill(
        0,
        middle ?? size.width,
        colors.app.removedGround,
        colors.removedMark,
      );
    }
    if (now) {
      fill(middle ?? 0, size.width, colors.app.addedGround, colors.addedMark);
    }
    if (middle != null) {
      canvas.drawRect(
        Rect.fromLTWH(middle - 0.5, 0, 1, size.height),
        Paint()..color = colors.app.divider,
      );
    }
  }

  @override
  bool shouldRepaint(_RowGround before) =>
      before.colors != colors ||
      before.old != old ||
      before.now != now ||
      before.middle != middle ||
      before.flash != flash;
}
