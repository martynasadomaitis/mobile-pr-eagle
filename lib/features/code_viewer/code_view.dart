import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

import '../../app/theme.dart';
import 'change_track.dart';
import 'code_colors.dart';
import 'code_document.dart';
import 'code_line_painter.dart';
import 'code_selection.dart';

/// Connects a toolbar to the [CodeView] it belongs to.
class CodeViewController extends ChangeNotifier {
  CodeViewState? _view;

  double _zoom = 1;
  bool _toolbarVisible = true;
  bool _hasPreviousChange = false;
  bool _hasNextChange = false;

  double get zoom => _zoom;

  /// False while the reader scrolls down.
  bool get toolbarVisible => _toolbarVisible;
  bool get hasPreviousChange => _hasPreviousChange;
  bool get hasNextChange => _hasNextChange;

  void resetZoom() => _view?.resetZoom();
  void previousChange() => _view?._goToChange(-1);
  void nextChange() => _view?._goToChange(1);

  void _update({
    double? zoom,
    bool? toolbarVisible,
    bool? hasPreviousChange,
    bool? hasNextChange,
  }) {
    final before = (_zoom, _toolbarVisible, _hasPreviousChange, _hasNextChange);
    _zoom = zoom ?? _zoom;
    _toolbarVisible = toolbarVisible ?? _toolbarVisible;
    _hasPreviousChange = hasPreviousChange ?? _hasPreviousChange;
    _hasNextChange = hasNextChange ?? _hasNextChange;
    final after = (_zoom, _toolbarVisible, _hasPreviousChange, _hasNextChange);
    if (before != after) notifyListeners();
  }
}

/// Scrollable code with pinch zoom, text selection and widgets between lines.
///
/// Lines have a fixed height, so a line's position is known without laying out
/// the ones above it. That keeps scrolling and zooming fast in long files.
class CodeView extends StatefulWidget {
  const CodeView({
    super.key,
    required this.lines,
    this.insets = const {},
    this.controller,
    this.topInset = 0,
    this.initialZoom = 1,
    this.onComment,
  });

  final List<CodeLine> lines;

  /// Widgets such as comments, keyed by the index of the line they follow.
  final Map<int, Widget> insets;
  final CodeViewController? controller;

  /// Empty space above the first line, for a toolbar that covers the code.
  final double topInset;
  final double initialZoom;

  /// Called with the first and last selected line index.
  final void Function(int first, int last)? onComment;

  static const minZoom = 0.6;
  static const maxZoom = 2.5;

  @override
  State<CodeView> createState() => CodeViewState();
}

/// A run of lines, and the widget after it if there is one.
class _Segment {
  _Segment(this.first, this.count, this.inset);

  final int first;
  final int count;
  final Widget? inset;

  int get last => first + count - 1;
}

class CodeViewState extends State<CodeView>
    with SingleTickerProviderStateMixin {
  final _scrollX = ScrollController();
  final _scrollY = ScrollController();
  final _area = GlobalKey();
  final _menu = OverlayPortalController();
  late final Listenable _scroll = Listenable.merge([_scrollX, _scrollY]);
  late final _physics = _PinchAwarePhysics(() => _pinching);

  late final CodeSelectionController selection = CodeSelectionController(
    widget.lines,
  )..addListener(_onSelectionChanged);
  late List<_Segment> _segments;

  /// Heights from the last layout, keyed like [CodeView.insets].
  final _insetHeights = <int, double>{};
  Size _viewport = Size.zero;

  /// Notifies when lines may have moved without scrolling.
  final _layoutChanged = _Signal();
  bool _layoutUpdatePending = false;
  CodeMetrics? _metrics;
  late CodeLayoutCache _cache;
  late double _contentWidth;

  late double _zoom = widget.initialZoom;
  double get zoom => _zoom;

  // Pinch
  final _pointers = <int, Offset>{};
  bool _pinching = false;
  ({double distance, double zoom, _Anchor anchor})? _pinch;
  Offset _focus = Offset.zero;

  // Changes
  /// First and last line of every run of changed lines.
  late List<(int, int)> _changes;

  /// The same runs, split into added and removed lines.
  late List<(int, int, CodeLineKind)> _changeParts;

  /// The change the arrows went to last. Cleared when the reader scrolls.
  int? _currentChange;
  ScrollDirection _direction = ScrollDirection.idle;

  // Selecting
  late final Ticker _autoScroll;
  Duration _lastTick = Duration.zero;
  Offset? _dragPoint;

  /// The area the finger has covered since the drag began.
  Rect _dragBounds = Rect.zero;
  void Function(Offset point)? _onDragTo;

  /// Whether the change track is being dragged.
  bool _seeking = false;

  @override
  void initState() {
    super.initState();
    _autoScroll = createTicker(_onAutoScroll);
    _segments = _buildSegments();
    _findChanges();
    _scroll.addListener(_hideMenu);
    _scrollY.addListener(_updateToolbar);
    _attachController();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final fontSize = MediaQuery.textScalerOf(context).scale(13);
    if (_metrics?.fontSize != fontSize) _measure(fontSize);
  }

  @override
  void didUpdateWidget(CodeView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.lines, widget.lines)) {
      selection.lines = widget.lines;
      // The selection is gone if the text changed.
      if (selection.a == null) _stopDrag();
      _measure(_metrics!.fontSize);
      _findChanges();
    }
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller?._view = null;
    }
    _attachController();
    _segments = _buildSegments();
  }

  @override
  void dispose() {
    if (widget.controller?._view == this) widget.controller?._view = null;
    _autoScroll.dispose();
    selection.dispose();
    _layoutChanged.dispose();
    _scrollX.dispose();
    _scrollY.dispose();
    _cache.dispose();
    super.dispose();
  }

  void _measure(double fontSize) {
    if (_metrics != null) _cache.dispose();
    final highest = widget.lines.fold(0, (n, l) => math.max(n, l.number ?? 0));
    final metrics = CodeMetrics(fontSize: fontSize, highestNumber: highest);
    _metrics = metrics;
    _cache = CodeLayoutCache(metrics);
    _contentWidth = metrics.contentWidth(widget.lines);
  }

  List<_Segment> _buildSegments() {
    final segments = <_Segment>[];
    var first = 0;
    for (final after in widget.insets.keys.toList()..sort()) {
      segments.add(_Segment(first, after + 1 - first, widget.insets[after]));
      first = after + 1;
    }
    return segments..add(_Segment(first, widget.lines.length - first, null));
  }

  void _attachController() {
    widget.controller?._view = this;
    _updateAfterLayout();
  }

  /// Updates whatever depends on where lines are: toolbar, handles and menu.
  /// Waits for the layout, because comment heights are not known before it.
  void _updateAfterLayout() {
    if (_layoutUpdatePending) return;
    _layoutUpdatePending = true;
    _afterFrame(() {
      _layoutUpdatePending = false;
      widget.controller?._update(zoom: _zoom);
      _updateToolbar();
      _layoutChanged.notify();
      // Showing it again moves it to the new place.
      _hideMenu();
      _showMenu();
    });
  }

  void _afterFrame(VoidCallback action) {
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (mounted) action();
    });
    SchedulerBinding.instance.ensureVisualUpdate();
  }

  // --- Changes

  void _findChanges() {
    _changes = [];
    _changeParts = [];
    _currentChange = null;
    for (var i = 0; i < widget.lines.length; i++) {
      final kind = widget.lines[i].kind;
      if (kind == CodeLineKind.context) continue;
      if (_changes.isNotEmpty && _changes.last.$2 == i - 1) {
        _changes.last = (_changes.last.$1, i);
      } else {
        _changes.add((i, i));
      }
      if (_changeParts.isNotEmpty &&
          _changeParts.last.$2 == i - 1 &&
          _changeParts.last.$3 == kind) {
        _changeParts.last = (_changeParts.last.$1, i, kind);
      } else {
        _changeParts.add((i, i, kind));
      }
    }
  }

  /// Where to scroll to show a change just below the toolbar, with two lines
  /// above it for context.
  double _offsetOfChange(int index) =>
      (_topOfLine(_changes[index].$1) - widget.topInset - 2 * _lineHeight)
          .clamp(0.0, _maxY);

  /// The change that an arrow leads to, or null at the ends of the file.
  int? _changeFrom(int step) {
    if (_currentChange case final current?) {
      final next = current + step;
      return next >= 0 && next < _changes.length ? next : null;
    }
    for (var i = 0; i < _changes.length; i++) {
      final index = step > 0 ? i : _changes.length - 1 - i;
      if ((_offsetOfChange(index) - _y) * step > 1) return index;
    }
    return null;
  }

  void _goToChange(int step) {
    final change = _changeFrom(step);
    if (change == null) return;
    final target = _offsetOfChange(change);
    // Long distances take no longer than short ones.
    const duration = Duration(milliseconds: 250);
    if ((target - _y).abs() > 3 * _viewport.height) {
      _scrollY.jumpTo(
        target - (target - _y).sign * math.min(_viewport.height, target),
      );
    }
    _currentChange = change;
    _scrollY.animateTo(target, duration: duration, curve: Curves.easeOut);
    _scrollX.animateTo(0, duration: duration, curve: Curves.easeOut);
    _updateToolbar();
  }

  /// Shows the toolbar when scrolling up or at the top, hides it when scrolling
  /// down, and keeps the arrows up to date.
  void _updateToolbar() {
    final controller = widget.controller;
    if (controller == null || !_scrollY.hasClients) return;
    controller._update(
      toolbarVisible: _y <= widget.topInset
          ? true
          : switch (_direction) {
              ScrollDirection.reverse => false,
              ScrollDirection.forward => true,
              ScrollDirection.idle => null,
            },
      hasPreviousChange: _changeFrom(-1) != null,
      hasNextChange: _changeFrom(1) != null,
    );
  }

  bool _onUserScroll(UserScrollNotification notification) {
    if (notification.metrics.axis != Axis.vertical) return false;
    // Two fingers moving apart also count as scrolling.
    _direction = _pinching ? ScrollDirection.idle : notification.direction;
    if (_direction != ScrollDirection.idle) _currentChange = null;
    _updateToolbar();
    return false;
  }

  // --- Change track

  List<TrackMark> _trackMarks() {
    final height = math.max(_contentHeight, _viewport.height);
    return [
      for (final (first, last, kind) in _changeParts)
        (
          top: _topOfLine(first) / height,
          bottom: (_topOfLine(last) + _lineHeight) / height,
          kind: kind,
        ),
    ];
  }

  TrackWindow _trackWindow() {
    final height = math.max(_contentHeight, _viewport.height);
    final top = _y.clamp(0.0, _maxY) / height;
    return (top: top, bottom: top + _viewport.height / height);
  }

  void _seek(double fraction) {
    if (_pinching) return;
    _seeking = true;
    _currentChange = null;
    _scrollY.jumpTo(
      (fraction * _contentHeight - _viewport.height / 2).clamp(0.0, _maxY),
    );
  }

  void _endSeek() {
    _seeking = false;
    _afterFrame(_onRest);
  }

  // --- Geometry. "Content" is measured from the top left of the whole file.

  double get _lineHeight => _metrics!.lineHeight * _zoom;
  double get _x => _scrollX.hasClients ? _scrollX.offset : 0;
  double get _y => _scrollY.hasClients ? _scrollY.offset : 0;
  double _insetHeight(_Segment segment) =>
      segment.inset == null ? 0 : _insetHeights[segment.last] ?? 0;

  double get _contentHeight =>
      widget.topInset +
      widget.lines.length * _lineHeight +
      _segments.fold(0.0, (sum, s) => sum + _insetHeight(s)) +
      _bottomPadding;
  double get _maxY => math.max(0, _contentHeight - _viewport.height);

  double _topOfLine(int line) {
    var insets = widget.topInset;
    for (final segment in _segments) {
      if (segment.first + segment.count > line) break;
      insets += _insetHeight(segment);
    }
    return line * _lineHeight + insets;
  }

  /// The line at a height, and how far down the line it is, from 0 to 1.
  (int, double) _lineAt(double contentY) {
    var top = widget.topInset;
    for (final segment in _segments) {
      final height = segment.count * _lineHeight;
      if (contentY < top + height || segment.inset == null) {
        final lines = (contentY - top) / _lineHeight;
        final last = math.max(0, widget.lines.length - 1);
        final line = math.max(0, math.min(last, segment.first + lines.floor()));
        return (line, (segment.first + lines - line).clamp(0.0, 1.0));
      }
      top += height;
      if (contentY < top + _insetHeight(segment)) {
        return (math.max(0, segment.last), 1);
      }
      top += _insetHeight(segment);
    }
    return (0, 0);
  }

  @visibleForTesting
  CodePosition positionAt(Offset local) =>
      _find(local, (text, point) => text.getPositionForOffset(point).offset);

  /// The start of the character at a place, rather than the closest gap
  /// between two characters.
  CodePosition _characterAt(Offset local) => _find(
    local,
    (text, point) =>
        text
            .getClosestGlyphForOffset(point)
            ?.graphemeClusterCodeUnitRange
            .start ??
        0,
  );

  CodePosition _find(
    Offset local,
    int Function(TextPainter text, Offset point) offsetIn,
  ) {
    final (index, _) = _lineAt(_y + local.dy);
    final line = widget.lines[index];
    final x = (_x + local.dx) / _zoom - _metrics!.gutterWidth;
    final offset = offsetIn(
      _cache.text(line),
      Offset(x, _metrics!.lineHeight / 2),
    );
    return CodePosition(index, line.toSource(offset));
  }

  /// The bottom of the caret at [position], relative to the viewport.
  @visibleForTesting
  Offset caretAt(CodePosition position) {
    final line = widget.lines[position.line];
    final x = _cache
        .text(line)
        .getOffsetForCaret(
          TextPosition(offset: line.toDisplay(position.offset)),
          Rect.zero,
        )
        .dx;
    return Offset(
      (_metrics!.gutterWidth + x) * _zoom - _x,
      _topOfLine(position.line) + _lineHeight - _y,
    );
  }

  // --- Pinch zoom

  void _onPointerDown(PointerDownEvent event) {
    _pointers[event.pointer] = event.localPosition;
    if (_pointers.length == 2) _startPinch();
  }

  void _onPointerMove(PointerMoveEvent event) {
    if (!_pointers.containsKey(event.pointer)) return;
    _pointers[event.pointer] = event.localPosition;
    final pinch = _pinch;
    if (pinch == null) return;
    final (distance, focus) = _fingers();
    _focus = focus;
    _setZoom(pinch.zoom * distance / pinch.distance, pinch.anchor, focus);
  }

  void _onPointerEnd(PointerEvent event) {
    if (_pointers.remove(event.pointer) == null) return;
    final pinch = _pinch;
    // Other fingers may now be the ones that are measured.
    if (_pointers.length >= 2) _startPinch();
    if (pinch != null && _pointers.length < 2) {
      _pinch = null;
      if ((_zoom - 1).abs() < 0.04) {
        _setZoom(1, pinch.anchor, _focus);
      }
    }
    // Scrolling stays off until every finger is up, so nothing jumps.
    if (_pointers.isEmpty && _pinching) {
      _afterFrame(() {
        if (_pointers.isNotEmpty) return;
        _pinching = false;
        _onRest();
      });
    }
  }

  void _startPinch() {
    _pinching = true;
    _stopDrag();
    _hideMenu();
    final (distance, focus) = _fingers();
    _focus = focus;
    _pinch = (
      distance: math.max(distance, 1),
      zoom: _zoom,
      anchor: _anchorAt(focus),
    );
  }

  (double, Offset) _fingers() {
    final [a, b, ...] = _pointers.values.toList();
    return ((a - b).distance, (a + b) / 2);
  }

  _Anchor _anchorAt(Offset local) {
    final y = _y + local.dy;
    final (line, fraction) = _lineAt(y);
    return (
      line: line,
      fraction: fraction,
      outside: y - _topOfLine(line) - fraction * _lineHeight,
      x: (_x + local.dx) / _zoom,
    );
  }

  /// Changes the zoom so that [anchor] ends up under [focus].
  void _setZoom(double value, _Anchor anchor, Offset focus) {
    final zoom = value.clamp(CodeView.minZoom, CodeView.maxZoom);
    final resized = zoom != _zoom;
    setState(() => _zoom = zoom);
    final width = math.max(_contentWidth * _zoom, _viewport.width);
    // New offsets are only valid at the new size, so they are set without
    // notifying. The rebuild requested above draws everything at both. At the
    // same size, as at the zoom limits, nothing would be drawn again.
    void move(ScrollController scroll, double offset) =>
        resized ? scroll.position.correctPixels(offset) : scroll.jumpTo(offset);
    final anchorY =
        _topOfLine(anchor.line) +
        anchor.fraction * _lineHeight +
        anchor.outside;
    move(_scrollY, (anchorY - focus.dy).clamp(0.0, _maxY));
    move(
      _scrollX,
      (anchor.x * _zoom - focus.dx).clamp(0.0, width - _viewport.width),
    );
    widget.controller?._update(zoom: zoom);
    _updateAfterLayout();
  }

  void resetZoom() {
    if (_zoom == 1) return;
    final change = _isScrolling ? _currentChange : null;
    // Stops any movement, because it aims at a place at the old zoom.
    for (final scroll in [_scrollX, _scrollY]) {
      scroll.jumpTo(scroll.offset);
    }
    final centre = _viewport.center(Offset.zero);
    // Keep the start of the lines in view rather than the middle.
    final focus = Offset(0, centre.dy);
    _hideMenu();
    _setZoom(1, _anchorAt(focus), focus);
    // An arrow was still on its way to a change.
    if (change != null) {
      _scrollY.position.correctPixels(_offsetOfChange(change));
      _scrollX.position.correctPixels(0);
    }
  }

  static const _bottomPadding = 80.0;

  // --- Selecting

  void _startWordSelection(LongPressStartDetails details) {
    if (_pinching || widget.lines.isEmpty) return;
    // A press on a comment is not meant for the code above it.
    if (_anchorAt(details.localPosition).outside.abs() > 1) return;
    HapticFeedback.selectionClick();
    final (start, end) = selection.wordAt(_characterAt(details.localPosition));
    selection.select(start, end);
    _beginDrag(details.localPosition, (point) {
      final position = _characterAt(point);
      // Grow by whole words, and always keep the first word selected.
      final (wordStart, wordEnd) = selection.wordAt(position);
      if (position.compareTo(start) < 0) {
        selection.select(wordStart, end);
      } else {
        selection.select(start, wordEnd.compareTo(end) < 0 ? end : wordEnd);
      }
    });
  }

  void _beginDrag(Offset point, void Function(Offset point) onDragTo) {
    _dragPoint = point;
    _dragBounds = point & Size.zero;
    _onDragTo = onDragTo;
    _hideMenu();
  }

  void _dragTo(Offset point) {
    if (_onDragTo == null) return;
    _dragPoint = point;
    _dragBounds = _dragBounds.expandToInclude(point & Size.zero);
    _onDragTo!(point);
    final atEdge = _edgeSpeed(point) != Offset.zero;
    if (atEdge && !_autoScroll.isActive) {
      _lastTick = Duration.zero;
      _autoScroll.start();
    } else if (!atEdge && _autoScroll.isActive) {
      _autoScroll.stop();
    }
  }

  void _endDrag() {
    if (_onDragTo == null) return;
    _stopDrag();
    _showMenu();
  }

  void _stopDrag() {
    _onDragTo = null;
    _dragPoint = null;
    _autoScroll.stop();
  }

  /// Scrolling speed in pixels per second when a drag is close to an edge.
  Offset _edgeSpeed(Offset point) {
    double speed(double at, double end, double lowest, double highest) {
      const zone = 48.0, fastest = 1400.0;
      // A drag that began near the edge must first move towards it.
      const least = 16.0;
      final before = zone - at, after = at - (end - zone);
      if (before > 0 && highest - at >= least) {
        return -fastest * math.min(1, before / zone);
      }
      if (after > 0 && at - lowest >= least) {
        return fastest * math.min(1, after / zone);
      }
      return 0;
    }

    final size = _viewport, bounds = _dragBounds;
    final vertical = speed(point.dy, size.height, bounds.top, bounds.bottom);
    final horizontal =
        speed(point.dx, size.width, bounds.left, bounds.right) / 2;
    bool canMove(ScrollController c, double v) =>
        v < 0 ? c.offset > 0 : v > 0 && c.offset < c.position.maxScrollExtent;
    return Offset(
      canMove(_scrollX, horizontal) ? horizontal : 0,
      canMove(_scrollY, vertical) ? vertical : 0,
    );
  }

  void _onAutoScroll(Duration elapsed) {
    final seconds = (elapsed - _lastTick).inMicroseconds / 1e6;
    _lastTick = elapsed;
    final point = _dragPoint;
    if (point == null) return;
    final step = _edgeSpeed(point) * seconds;
    void move(ScrollController c, double by) {
      if (by == 0) return;
      c.jumpTo((c.offset + by).clamp(0.0, c.position.maxScrollExtent));
    }

    move(_scrollX, step.dx);
    move(_scrollY, step.dy);
    _onDragTo?.call(point);
  }

  // --- Selection menu

  bool get _isScrolling =>
      _scrollX.position.isScrollingNotifier.value ||
      _scrollY.position.isScrollingNotifier.value;

  /// Shows the menu if part of the selection is on screen and at rest.
  void _showMenu() {
    if (selection.isEmpty || _onDragTo != null) return;
    if (_pinching || _seeking || _isScrolling) return;
    final top = caretAt(selection.start).dy - _lineHeight;
    if (top < _viewport.height && caretAt(selection.end).dy > 0) _menu.show();
  }

  bool _onScrollEnd(ScrollEndNotification notification) {
    // The scroll position still counts as moving during this call.
    _afterFrame(_onRest);
    return false;
  }

  /// Runs when the code may have stopped moving.
  void _onRest() {
    if (_pinching || _seeking || _isScrolling) return;
    if (_currentChange case final change?) {
      final top = _topOfLine(_changes[change].$1) - _y;
      if (top < 0 || top > _viewport.height) {
        // The reader has moved on, so the arrows start from the screen again.
        _currentChange = null;
        _updateToolbar();
      }
    }
    _showMenu();
  }

  void _onSelectionChanged() {
    if (selection.a == null) _stopDrag();
    _hideMenu();
  }

  void _hideMenu() {
    if (_menu.isShowing) _menu.hide();
  }

  Future<void> _copy() async {
    final text = selection.text;
    selection.clear();
    await Clipboard.setData(ClipboardData(text: text));
  }

  Widget _buildMenu(BuildContext context) {
    final area = _area.currentContext?.findRenderObject() as RenderBox?;
    if (selection.isEmpty || area == null) return const SizedBox.shrink();
    double clampY(double y) => y.clamp(0.0, area.size.height);
    final start = caretAt(selection.start), end = caretAt(selection.end);
    final oneLine = selection.start.line == selection.end.line;
    final x = (oneLine ? (start.dx + end.dx) / 2 : area.size.width / 2).clamp(
      0.0,
      area.size.width,
    );
    // Used when there is no room above the selection. Leaves room for the
    // handles. A selection that fills the screen has the menu in its middle.
    const menuSpace = 72.0;
    var below = clampY(end.dy) + 24;
    if (below > area.size.height - menuSpace) below = area.size.height / 2;
    return AdaptiveTextSelectionToolbar.buttonItems(
      anchors: TextSelectionToolbarAnchors(
        primaryAnchor: area.localToGlobal(
          Offset(x, clampY(start.dy - _lineHeight)),
        ),
        secondaryAnchor: area.localToGlobal(Offset(x, below)),
      ),
      buttonItems: [
        ContextMenuButtonItem(
          type: ContextMenuButtonType.copy,
          onPressed: _copy,
        ),
        if (widget.onComment case final onComment?)
          ContextMenuButtonItem(
            label: 'Comment',
            onPressed: () {
              final first = selection.start.line, end = selection.end;
              // At the start of a line, nothing on that line is selected.
              final last = end.offset == 0 && end.line > first
                  ? end.line - 1
                  : end.line;
              selection.clear();
              onComment(first, last);
            },
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return OverlayPortal(
      controller: _menu,
      overlayChildBuilder: _buildMenu,
      child: LayoutBuilder(
        key: _area,
        builder: (context, constraints) {
          final viewport = Size(
            math.max(0, constraints.maxWidth - ChangeTrack.width),
            constraints.maxHeight,
          );
          if (viewport != _viewport) _updateAfterLayout();
          _viewport = viewport;
          return Stack(
            // Fills the viewer even while the handles are hidden.
            fit: StackFit.expand,
            children: [
              Positioned.fill(
                right: ChangeTrack.width,
                child: _buildCode(_viewport.width),
              ),
              // Fills the strip above the track when the toolbar is hidden.
              Positioned(
                top: 0,
                right: 0,
                width: ChangeTrack.width,
                height: widget.topInset,
                child: const ColoredBox(color: CodeColors.track),
              ),
              Positioned(
                top: widget.topInset,
                bottom: 0,
                right: 0,
                width: ChangeTrack.touchWidth,
                child: ChangeTrack(
                  scroll: _scrollY,
                  marks: _trackMarks,
                  window: _trackWindow,
                  onSeek: _seek,
                  onSeekEnd: _endSeek,
                ),
              ),
              _SelectionHandle(view: this, isA: true),
              _SelectionHandle(view: this, isA: false),
            ],
          );
        },
      ),
    );
  }

  Widget _buildCode(double viewportWidth) {
    return Listener(
      onPointerDown: _onPointerDown,
      onPointerMove: _onPointerMove,
      onPointerUp: _onPointerEnd,
      onPointerCancel: _onPointerEnd,
      child: NotificationListener<ScrollNotification>(
        onNotification: (notification) => switch (notification) {
          UserScrollNotification() => _onUserScroll(notification),
          ScrollEndNotification() => _onScrollEnd(notification),
          _ => false,
        },
        child: GestureDetector(
          onTap: () {
            // The first finger of a quick pinch can count as a tap.
            if (!_pinching) selection.clear();
          },
          onLongPressStart: _startWordSelection,
          onLongPressMoveUpdate: (details) => _dragTo(details.localPosition),
          onLongPressEnd: (_) => _endDrag(),
          onLongPressCancel: _endDrag,
          child: ColoredBox(
            color: AppColors.surface,
            child: RawScrollbar(
              controller: _scrollX,
              // Always there when lines are wider than the screen.
              thumbVisibility: true,
              interactive: false,
              thumbColor: AppColors.ink.withAlpha(0x80),
              radius: const Radius.circular(2),
              thickness: 4,
              crossAxisMargin: 2,
              mainAxisMargin: 2,
              child: SingleChildScrollView(
                controller: _scrollX,
                scrollDirection: Axis.horizontal,
                physics: _physics,
                child: SizedBox(
                  width: math.max(_contentWidth * _zoom, viewportWidth),
                  child: ScrollConfiguration(
                    behavior: ScrollConfiguration.of(
                      context,
                    ).copyWith(scrollbars: false),
                    child: CustomScrollView(
                      controller: _scrollY,
                      physics: _physics,
                      slivers: [
                        SliverPadding(
                          padding: EdgeInsets.only(top: widget.topInset),
                        ),
                        for (final segment in _segments) ...[
                          SliverFixedExtentList.builder(
                            itemExtent: _lineHeight,
                            itemCount: segment.count,
                            addAutomaticKeepAlives: false,
                            itemBuilder: (_, i) =>
                                _buildLine(segment.first + i),
                          ),
                          if (segment.inset != null)
                            SliverToBoxAdapter(
                              key: ValueKey(segment.last),
                              child: _ReportHeight(
                                onHeight: (h) =>
                                    _onInsetHeight(segment.last, h),
                                child: _StickyLeft(
                                  scroll: _scrollX,
                                  width: viewportWidth,
                                  child: segment.inset!,
                                ),
                              ),
                            ),
                        ],
                        const SliverPadding(
                          padding: EdgeInsets.only(bottom: _bottomPadding),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _onInsetHeight(int line, double height) {
    if (_insetHeights[line] == height) return;
    _insetHeights[line] = height;
    _updateAfterLayout();
  }

  Widget _buildLine(int index) {
    final line = widget.lines[index];
    return Semantics(
      label: line.text,
      child: CustomPaint(
        size: Size.infinite,
        painter: CodeLinePainter(
          index: index,
          line: line,
          zoom: _zoom,
          cache: _cache,
          selection: selection,
        ),
      ),
    );
  }
}

/// A spot in the code, independent of zoom. `outside` is how many pixels it is
/// below the line, inside a comment for example, or above the first line.
typedef _Anchor = ({int line, double fraction, double outside, double x});

class _Signal extends ChangeNotifier {
  void notify() => notifyListeners();
}

/// Stops one-finger scrolling from fighting with a pinch.
class _PinchAwarePhysics extends ScrollPhysics {
  const _PinchAwarePhysics(this.isPinching, {super.parent});

  final ValueGetter<bool> isPinching;

  @override
  _PinchAwarePhysics applyTo(ScrollPhysics? ancestor) =>
      _PinchAwarePhysics(isPinching, parent: buildParent(ancestor));

  @override
  double applyPhysicsToUserOffset(ScrollMetrics position, double offset) =>
      isPinching() ? 0 : super.applyPhysicsToUserOffset(position, offset);

  @override
  Simulation? createBallisticSimulation(
    ScrollMetrics position,
    double velocity,
  ) =>
      isPinching() ? null : super.createBallisticSimulation(position, velocity);
}

/// Tells the viewer how tall a widget between lines is.
class _ReportHeight extends SingleChildRenderObjectWidget {
  const _ReportHeight({required this.onHeight, super.child});

  final ValueChanged<double> onHeight;

  @override
  _RenderReportHeight createRenderObject(BuildContext context) =>
      _RenderReportHeight(onHeight);

  @override
  void updateRenderObject(BuildContext context, _RenderReportHeight object) =>
      object.onHeight = onHeight;
}

class _RenderReportHeight extends RenderProxyBox {
  _RenderReportHeight(this.onHeight);

  ValueChanged<double> onHeight;

  @override
  void performLayout() {
    super.performLayout();
    onHeight(size.height);
  }
}

/// Keeps a widget in view while the code scrolls sideways.
class _StickyLeft extends StatelessWidget {
  const _StickyLeft({
    required this.scroll,
    required this.width,
    required this.child,
  });

  final ScrollController scroll;
  final double width;
  final Widget child;

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: scroll,
    builder: (_, child) => Transform.translate(
      offset: Offset(scroll.hasClients ? scroll.offset : 0, 0),
      child: child,
    ),
    child: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(width: width, child: child),
    ),
  );
}

/// One of the two drag handles. It keeps its own end of the selection even
/// when it is dragged past the other one.
class _SelectionHandle extends StatefulWidget {
  const _SelectionHandle({required this.view, required this.isA});

  final CodeViewState view;
  final bool isA;

  @override
  State<_SelectionHandle> createState() => _SelectionHandleState();
}

class _SelectionHandleState extends State<_SelectionHandle> {
  static const _touchSize = 48.0;

  Offset _grip = Offset.zero;
  bool _dragging = false;

  Offset _local(Offset global) =>
      (widget.view._area.currentContext!.findRenderObject() as RenderBox)
          .globalToLocal(global);

  void _start(DragStartDetails details) {
    final view = widget.view, selection = view.selection;
    final mine = widget.isA ? selection.a! : selection.b!;
    // Aim at the middle of the line instead of the handle under the finger.
    final target = view.caretAt(mine) - Offset(0, view._lineHeight / 2);
    _grip = target - _local(details.globalPosition);
    setState(() => _dragging = true);
    view._beginDrag(target, (point) {
      final position = view.positionAt(point);
      final other = widget.isA ? selection.b! : selection.a!;
      if (position == other) return;
      widget.isA
          ? selection.select(position, other)
          : selection.select(other, position);
    });
  }

  void _end() {
    if (!_dragging) return;
    setState(() => _dragging = false);
    widget.view._endDrag();
  }

  @override
  Widget build(BuildContext context) {
    final view = widget.view, selection = view.selection;
    return AnimatedBuilder(
      animation: Listenable.merge([
        selection,
        view._scroll,
        view._layoutChanged,
      ]),
      builder: (context, _) {
        if (selection.isEmpty) return const SizedBox.shrink();
        final mine = widget.isA ? selection.a! : selection.b!;
        final isStart = mine == selection.start;
        final caret = view.caretAt(mine);
        final size = view._viewport;
        final visible =
            caret.dx >= -1 &&
            caret.dx <= size.width + 1 &&
            caret.dy >= 0 &&
            caret.dy <= size.height + 1;
        final type = isStart
            ? TextSelectionHandleType.left
            : TextSelectionHandleType.right;
        return Positioned(
          left: caret.dx - (isStart ? _touchSize - 8 : 8),
          top: caret.dy - 4,
          width: _touchSize,
          height: _touchSize,
          // Stays in place while hidden, so a drag survives auto-scrolling.
          child: IgnorePointer(
            ignoring: !visible && !(_dragging && view._onDragTo != null),
            child: Opacity(
              opacity: visible ? 1 : 0,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onPanStart: _start,
                onPanUpdate: (d) =>
                    view._dragTo(_local(d.globalPosition) + _grip),
                onPanEnd: (_) => _end(),
                onPanCancel: _end,
                child: Align(
                  alignment: isStart ? Alignment.topRight : Alignment.topLeft,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(8, 4, 8, 0),
                    child: materialTextSelectionControls.buildHandle(
                      context,
                      type,
                      view._lineHeight,
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
