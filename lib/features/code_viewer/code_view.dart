import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

import '../../app/theme.dart';
import '../../app/widgets/scroll_to_show.dart';
import '../../app/widgets/sideways.dart';
import '../../app/widgets/toolbar.dart';
import 'change_track.dart';
import 'code_colors.dart';
import 'code_document.dart';
import 'code_line_painter.dart';
import 'code_rows.dart';
import 'code_selection.dart';
import 'sliver_rows.dart';

/// What the arrows and the zoom button of a [CodeViewController] control.
abstract interface class ViewedChanges {
  /// Moves to the next change, or to the previous one when [step] is -1.
  void goToChange(int step);
  void resetZoom();
}

/// Connects a toolbar to the [CodeView] it belongs to. A view that replaces
/// another one with the same controller keeps its zoom and place in the file.
class CodeViewController extends ChangeNotifier {
  CodeViewController({this._zoom = 1, this.onZoom});

  /// Called when the reader has chosen another [zoom].
  final ValueChanged<double>? onZoom;

  ViewedChanges? _view;
  _Place? _place;

  /// The place in the preview of a document, which counts blocks, not lines.
  int? documentPlace;

  double _zoom;
  bool _toolbarVisible = true;
  bool _hasPreviousChange = false;
  bool _hasNextChange = false;

  double get zoom => _zoom;

  /// False while the reader scrolls down.
  bool get toolbarVisible => _toolbarVisible;
  bool get hasPreviousChange => _view != null && _hasPreviousChange;
  bool get hasNextChange => _view != null && _hasNextChange;

  void resetZoom() {
    // Without code on screen, the next code starts at this zoom.
    final view = _view;
    view == null ? update(zoom: 1) : view.resetZoom();
    onZoom?.call(1);
  }

  void previousChange() => _view?.goToChange(-1);
  void nextChange() => _view?.goToChange(1);

  bool _isDisposed = false;

  @override
  void dispose() {
    _isDisposed = true;
    super.dispose();
  }

  /// Lets the bars control [view], which [update]s them.
  void attach(ViewedChanges view) => _view = view;

  void detach(ViewedChanges view) {
    if (_view != view) return;
    _view = null;
    // A message can take the place of the code. The bars then have to be there,
    // without arrows. This runs while widgets are removed, so it has to wait.
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (_isDisposed || _view != null) return;
      _toolbarVisible = true;
      _hasPreviousChange = _hasNextChange = false;
      notifyListeners();
    });
  }

  void update({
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
    this.oldLines,
    this.insets = const {},
    this.comments = const {},
    this.controller,
    this.topInset = 0,
    this.bottomInset = 0,
    this.tintChanges = true,
    this.wraps = false,
    this.split = 0.5,
    this.onSplit,
    this.onComment,
    this.focus,
    this.focusedInset,
    this.isFocusHigh = false,
  }) : assert(oldLines == null || oldLines.length == lines.length);

  final List<CodeLine?> lines;

  /// Shown to the left of [lines]. Both then wrap at the width of the wider
  /// side, and the narrower one scrolls sideways on its own. A
  /// line on either side is null where only the other side has one.
  final List<CodeLine?>? oldLines;

  /// Widgets such as comments, keyed by the index of the line they follow. The
  /// index is -1 above the first line. A [PreferredSizeWidget] has a known
  /// height, so that the code around it can stay in place.
  final Map<int, Widget> insets;

  /// The indexes in [insets] that have comments, and whether all of these are
  /// resolved. The scrollbar shows where they are.
  final Map<int, bool> comments;
  final CodeViewController? controller;

  /// Empty space above the first line, for a toolbar that covers the code.
  final double topInset;

  /// Space for a bar that covers the bottom while the toolbar shows.
  final double bottomInset;

  /// Whether changed lines have a coloured background and a + or − sign, and
  /// not only a mark beside their number.
  final bool tintChanges;

  /// Whether long lines continue on the next line of text, instead of scrolling
  /// sideways. With [oldLines] they always do.
  final bool wraps;

  /// The share of the width that [oldLines] get.
  final double split;

  /// Called when the reader has dragged the separator to another [split].
  final ValueChanged<double>? onSplit;

  /// Called with the first and last index of the lines to comment on, after
  /// tapping a line number or choosing it for selected text. The column is 0
  /// for [oldLines] when there are any.
  final void Function(int column, int first, int last)? onComment;

  /// The first and last index of lines that the reader is writing about. They
  /// are marked, and stay in sight when the keyboard opens.
  final (int, int)? focus;

  /// The key of something in [insets] that has to stay in sight instead.
  final GlobalKey? focusedInset;

  /// Whether to show that in the upper half, with room for what follows it.
  final bool isFocusHigh;

  static const minZoom = 0.6;
  static const maxZoom = 2.5;

  /// How far the separator can go to either side.
  static const minSplit = 0.1;
  static const maxSplit = 0.9;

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
    with TickerProviderStateMixin
    implements ViewedChanges {
  final _scrollX = ScrollController();

  /// The old and the new side each scroll sideways on their own.
  final _sideScrolls = [ScrollController(), ScrollController()];
  final _scrollY = _StartingScrollController();
  final _area = GlobalKey();
  final _menu = OverlayPortalController();
  late final Listenable _scroll = Listenable.merge([
    _scrollX,
    _scrollY,
    ..._sideScrolls,
  ]);
  late final _physics = _PinchAwarePhysics(() => _pinching);

  late final CodeSelectionController selection = CodeSelectionController(
    _columnsOf(widget),
  )..addListener(_onSelectionChanged);
  late List<_Segment> _segments;
  late CodeRows _rows;

  /// Where to scroll to once the size of the view is known.
  _Place? _startPlace;

  /// Heights from the last layout, keyed like [CodeView.insets].
  final _insetHeights = <int, double>{};
  Size _viewport = Size.zero;

  /// Notifies when lines may have moved without scrolling.
  final _layoutChanged = _Signal();
  bool _layoutUpdatePending = false;
  CodeMetrics? _metrics;
  late CodeLayoutCache _cache;

  /// How wide each column has to be at 100% zoom to show its longest line.
  late List<double> _contentWidths;

  late double _zoom = widget.controller?.zoom ?? 1;
  double get zoom => _zoom;

  // Pinch
  final _pointers = <int, Offset>{};
  bool _pinching = false;
  ({double distance, double zoom, _Anchor anchor})? _pinch;
  Offset _focus = Offset.zero;

  // Changes
  /// First and last line of every run of changed lines.
  late List<(int, int)> _changes;

  /// The same runs, split into added and removed lines. The last row comes
  /// before the first one where removed lines are not shown.
  late List<(int, int, LineKind)> _changeParts;

  /// The change the arrows went to last. Cleared when the reader scrolls.
  int? _currentChange;

  /// First and last line of the change that an arrow led to, which lights up
  /// for a moment.
  (int, int)? _flashed;
  late final _flashTime = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
    // It tells something, so it also shows where animations are turned off.
    animationBehavior: AnimationBehavior.preserve,
  );

  /// Stays strong until the code has arrived, and then fades.
  late final Animation<double> _flash = _flashTime.drive(
    Tween(
      begin: 1.0,
      end: 0.0,
    ).chain(CurveTween(curve: const Interval(0.4, 1, curve: Curves.easeOut))),
  );
  ScrollDirection _direction = ScrollDirection.idle;
  final _barScroll = BarScroll();

  // Selecting
  late final Ticker _autoScroll;
  Duration _lastTick = Duration.zero;
  Offset? _dragPoint;

  /// The area the finger has covered since the drag began.
  Rect _dragBounds = Rect.zero;
  void Function(Offset point)? _onDragTo;

  /// Whether the change track or the separator is being dragged.
  bool _draggingControl = false;

  late double _split;

  void _setSplit(double value) => _split = value.isFinite
      ? value.clamp(CodeView.minSplit, CodeView.maxSplit)
      : 0.5;

  @override
  void initState() {
    super.initState();
    _autoScroll = createTicker(_onAutoScroll);
    _setSplit(widget.split);
    _startPlace = widget.controller?._place;
    widget.controller?._place = null;
    _segments = _buildSegments();
    _findChanges();
    _scroll.addListener(_hideMenu);
    _scrollY.addListener(_updateToolbar);
    _scrollY.addListener(_noteMove);
    _attachController();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final fontSize = MediaQuery.textScalerOf(context).scale(13);
    final colors = context.codeColors;
    if (_metrics?.fontSize == fontSize) {
      if (_cache.colors == colors) return;
      _cache.dispose();
      _cache = CodeLayoutCache(_metrics!, colors);
      return;
    }
    if (_metrics == null) return _measure(fontSize);
    _keepingPlace(() => _measure(fontSize));
    _updateAfterLayout();
  }

  @override
  void didUpdateWidget(CodeView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller?.detach(this);
    }
    if (oldWidget.split != widget.split && widget.split != _split) {
      _moveSplit(widget.split);
    }
    if (identical(oldWidget.lines, widget.lines) &&
        identical(oldWidget.oldLines, widget.oldLines)) {
      void replace() {
        if (oldWidget.wraps != widget.wraps) _updateRows();
        _segments = _buildSegments();
      }

      // Comments that arrive late must not move the code. At the very top they
      // may, or a message there would stay out of sight.
      !_scrollY.hasClients || _y <= 0 ? replace() : _keepingPlace(replace);
    } else {
      final columns = _columnsOf(widget);
      final sameText = selection.replaceLines(columns);
      if (selection.a == null) _stopDrag();
      void replace() {
        _measure(_metrics!.fontSize);
        _findChanges();
        _segments = _buildSegments();
      }

      if (sameText) {
        // Usually only colours have arrived, so the arrows go on from here.
        final current = _currentChange, flashed = _flashed;
        final count = _changes.length;
        oldWidget.wraps == widget.wraps ? replace() : _keepingPlace(replace);
        if (_changes.length == count) {
          _currentChange = current;
          _flashed = flashed;
        }
      } else {
        _keepingPlace(replace);
      }
    }
    if (oldWidget.focus != widget.focus ||
        oldWidget.focusedInset != widget.focusedInset) {
      _afterFrame(_revealFocus);
    }
    _attachController();
  }

  @override
  void deactivate() {
    if (widget.controller?._view == this && _scrollY.hasClients) {
      widget.controller?._place = _place;
    }
    // Turning the phone ends a drag without telling. Others cannot be told
    // while widgets are removed.
    if (_draggingControl && _split != widget.split) {
      final onSplit = widget.onSplit, split = _split;
      SchedulerBinding.instance.addPostFrameCallback(
        (_) => onSplit?.call(split),
      );
    }
    super.deactivate();
  }

  @override
  void dispose() {
    widget.controller?.detach(this);
    _autoScroll.dispose();
    _flashTime.dispose();
    selection.dispose();
    _layoutChanged.dispose();
    _scrollX.dispose();
    for (final scroll in _sideScrolls) {
      scroll.dispose();
    }
    _scrollY.dispose();
    _cache.dispose();
    super.dispose();
  }

  void _measure(double fontSize) {
    if (_metrics != null) _cache.dispose();
    final columns = _columnsOf(widget);
    var highest = 0;
    for (final lines in columns) {
      for (final line in lines) {
        highest = math.max(highest, line?.number ?? 0);
      }
    }
    final metrics = CodeMetrics(fontSize: fontSize, highestNumber: highest);
    _metrics = metrics;
    _cache = CodeLayoutCache(metrics, context.codeColors);
    _contentWidths = [for (final lines in columns) metrics.contentWidth(lines)];
    _rows = CodeRows(columns, _partWidth);
  }

  static List<List<CodeLine?>> _columnsOf(CodeView widget) => [
    ?widget.oldLines,
    widget.lines,
  ];

  bool get _isSideBySide => widget.oldLines != null;
  bool get _wraps => _isSideBySide || widget.wraps;

  /// The widths of the old and the new lines at 100% zoom.
  List<double> get _columnWidths => CodeMetrics.columnWidths(
    _viewport.width / _zoom,
    _isSideBySide ? 2 : 1,
    _split,
  );

  /// Where long lines wrap, or null when they do not. Of two sides, the wider
  /// one decides it for both. A narrow side scrolls sideways instead, because
  /// wrapping its lines there would only pull the ones on the wide side apart.
  int? get _partWidth => _wraps && !_viewport.isEmpty
      ? _metrics!.partWidth(_columnWidths.reduce(math.max))
      : null;

  /// Wraps lines again after the zoom or the size of the view has changed.
  void _updateRows() {
    if (_partWidth == _rows.partWidth) return;
    _rows = CodeRows(_rows.columns, _partWidth);
  }

  List<_Segment> _buildSegments() {
    final segments = <_Segment>[];
    final count = widget.lines.length;
    // Anything meant for a line that is not there comes after the last one.
    final insets = <int, List<Widget>>{};
    for (final after in widget.insets.keys.toList()..sort()) {
      insets
          .putIfAbsent(after.clamp(-1, count - 1), () => [])
          .add(widget.insets[after]!);
    }
    var first = 0;
    for (final MapEntry(key: after, value: widgets) in insets.entries) {
      if (widgets case [final PreferredSizeWidget only]) {
        _insetHeights[after] = only.preferredSize.height;
      }
      segments.add(
        _Segment(
          first,
          after + 1 - first,
          widgets.length == 1
              ? widgets.single
              : Column(mainAxisSize: MainAxisSize.min, children: widgets),
        ),
      );
      first = after + 1;
    }
    _insetHeights.removeWhere((after, _) => !insets.containsKey(after));
    _insetTotals = null;
    return segments..add(_Segment(first, count - first, null));
  }

  void _attachController() {
    widget.controller?.attach(this);
    _updateAfterLayout();
  }

  /// Updates whatever depends on where lines are: toolbar, handles and menu.
  /// Waits for the layout, because comment heights are not known before it.
  void _updateAfterLayout() {
    if (_layoutUpdatePending) return;
    _layoutUpdatePending = true;
    _afterFrame(() {
      _layoutUpdatePending = false;
      widget.controller?.update(zoom: _zoom);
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

  // --- Place in the file

  /// What is just below the toolbar.
  _Place get _place {
    final y = _y + widget.topInset;
    final (row, fraction) = _lineAt(y);
    CodeLine? removed;
    for (final lines in _rows.columns) {
      final line = lines.elementAtOrNull(row);
      if (line?.kind == LineKind.removed) removed = line;
    }
    final now = _rows.columns.last.indexWhere(_isInNewFile, row);
    return (
      removed: removed?.number,
      now: now < 0 ? null : _rows.columns.last[now]!.number,
      fraction: fraction,
      outside: _rows.length == 0
          ? 0
          : y - _topOfRow(row) - fraction * _heightOfRow(row),
      distance: now < 0 ? 0 : _topOfRow(now) - y,
    );
  }

  static bool _isInNewFile(CodeLine? line) =>
      line != null && line.kind != LineKind.removed && line.number != null;

  /// Where to scroll to, to show [place] at the same height as before. A line
  /// that is not shown now gives way to the next one.
  double _offsetOfPlace(_Place place) {
    if (_rows.length == 0) return 0;
    double scrollTo(double y) => (y - widget.topInset).clamp(0.0, _maxY);
    double inside(int row) =>
        _topOfRow(row) + place.fraction * _heightOfRow(row) + place.outside;

    if (place.removed case final number?) {
      for (final lines in _rows.columns) {
        final row = lines.indexWhere(
          (l) => l?.kind == LineKind.removed && l!.number == number,
        );
        if (row >= 0) return scrollTo(inside(row));
      }
    }
    final lines = _rows.columns.last;
    final row = place.now == null
        ? -1
        : lines.indexWhere(
            (line) => _isInNewFile(line) && line!.number! >= place.now!,
          );
    // The place was after the last line that is here.
    if (row < 0) return scrollTo(_topOfRow(lines.length - 1));
    if (place.removed == null && lines[row]!.number == place.now) {
      return scrollTo(inside(row));
    }
    // After many removed lines that are not here, it was far below.
    return scrollTo(
      _topOfRow(row) - place.distance.clamp(0.0, 3 * _lineHeight),
    );
  }

  /// Runs [change], which moves lines, and keeps the first ones where they are.
  void _keepingPlace(VoidCallback change) {
    if (!_scrollY.hasClients) return change();
    final place = _place, before = _y;
    final isMoving = _isScrolling && _pointers.isEmpty;
    // An arrow is on its way to this line.
    final goal = _currentChange == null || !isMoving
        ? null
        : _lineOfChange(_changes[_currentChange!]);
    change();
    _scrollY.position.correctPixels(_offsetOfPlace(place));
    // It knew its line by an index that is no longer right.
    if (_pinch != null) _measurePinch();
    _afterFrame(() {
      // The heights of comments are known only now.
      final offset = _offsetOfPlace(place);
      // Any movement still aims at a place among the old lines.
      final hasMoved = (offset - before).abs() > 1;
      if ((offset - _y).abs() > 1 || isMoving && hasMoved) {
        _scrollY.jumpTo(offset);
      }
      if (goal == null) return;
      final index = _changes.indexWhere(
        (change) => _lineOfChange(change) == goal,
      );
      if (index >= 0) _moveToChange(index);
    });
  }

  /// Whether the code was moved after the last layout. Positions on the screen
  /// are out of date then, until the next one.
  bool _movedAfterLayout = false;

  void _noteMove() {
    if (_movedAfterLayout ||
        SchedulerBinding.instance.schedulerPhase !=
            SchedulerPhase.postFrameCallbacks) {
      return;
    }
    _movedAfterLayout = true;
    _afterFrame(() => _movedAfterLayout = false);
  }

  /// Scrolls as far as needed to show what the reader writes about.
  void _revealFocus() {
    if (_movedAfterLayout) return _afterFrame(_revealFocus);
    if (_pinching || !_scrollY.hasClients) return;
    final from = widget.topInset;
    final end = _viewport.height - widget.bottomInset - 8;
    final to = widget.isFocusHigh ? (from + end) / 2 : end;
    final double by;
    final area = _area.currentContext?.findRenderObject();
    final inset = widget.focusedInset?.currentContext?.findRenderObject();
    if (inset is RenderBox && area != null) {
      final top = inset.localToGlobal(Offset.zero, ancestor: area).dy;
      by = scrollToShow(top, top + inset.size.height, from: from, to: to);
    } else if (widget.focus case (
      final first,
      final last,
    ) when last < _rows.length) {
      final top = _topOfRow(first) - _y, bottom = _bottomOfRow(last) - _y;
      // The reader may be in the middle of a very tall line, and stays there.
      by = bottom - top > to - from
          ? 0.0.clamp(top - from, bottom - to)
          : scrollToShow(top, bottom, from: from, to: to);
    } else {
      return;
    }
    final offset = (_y + by).clamp(0.0, _maxY);
    if ((offset - _y).abs() > 1) _scrollY.jumpTo(offset);
  }

  /// Tells the first line of a change apart from other lines.
  (LineKind, int?) _lineOfChange((int, int) change) {
    final line = _rows.columns
        .map((lines) => lines[change.$1])
        .firstWhere((line) => line?.isChanged ?? false)!;
    return (line.kind, line.number);
  }

  // --- Changes

  void _findChanges() {
    _changes = [];
    _changeParts = [];
    _currentChange = null;
    _flashed = null;
    void addPart(int first, int last, LineKind kind) {
      final part = _changeParts.lastOrNull;
      if (part != null && part.$2 == first - 1 && part.$3 == kind) {
        _changeParts.last = (part.$1, last, kind);
      } else {
        _changeParts.add((first, last, kind));
      }
    }

    final columns = _columnsOf(widget);
    for (final lines in columns) {
      for (final (row, line) in lines.indexed) {
        if (line == null) continue;
        if (line.removedAbove) addPart(row, row - 1, LineKind.removed);
        if (line.kind != LineKind.context) addPart(row, row, line.kind);
        if (line.removedBelow) addPart(row + 1, row, LineKind.removed);
      }
    }
    for (var row = 0; row < widget.lines.length; row++) {
      if (!columns.any((lines) => lines[row]?.isChanged ?? false)) continue;
      if (_changes.isNotEmpty && _changes.last.$2 == row - 1) {
        _changes.last = (_changes.last.$1, row);
      } else {
        _changes.add((row, row));
      }
    }
  }

  /// Where to scroll to show a change just below the toolbar, with two lines
  /// above it for context.
  double _offsetOfChange(int index) =>
      (_topOfRow(_changes[index].$1) - widget.topInset - 2 * _lineHeight).clamp(
        0.0,
        _maxY,
      );

  /// The change that an arrow leads to, or null at the ends of the file.
  int? _changeFrom(int step) {
    if (_currentChange case final current?) {
      final next = current + step;
      return next >= 0 && next < _changes.length ? next : null;
    }
    // Later changes are never further up, so the first one that is below the
    // place looked for can be found by halving.
    final limit = step > 0 ? _y + 1 : _y - 1;
    var low = 0, high = _changes.length;
    while (low < high) {
      final middle = (low + high) >> 1;
      final offset = _offsetOfChange(middle);
      if (step > 0 ? offset > limit : offset >= limit) {
        high = middle;
      } else {
        low = middle + 1;
      }
    }
    final index = step > 0 ? low : low - 1;
    return index >= 0 && index < _changes.length ? index : null;
  }

  @override
  void goToChange(int step) {
    final change = _changeFrom(step);
    if (change != null) _moveToChange(change);
  }

  void _moveToChange(int change) {
    final target = _offsetOfChange(change);
    // Long distances take no longer than short ones.
    const duration = Duration(milliseconds: 250);
    if ((target - _y).abs() > 3 * _viewport.height) {
      _scrollY.jumpTo(
        target - (target - _y).sign * math.min(_viewport.height, target),
      );
    }
    setState(() {
      _currentChange = change;
      _flashed = _changes[change];
    });
    _flashTime.forward(from: 0);
    _scrollY.animateTo(target, duration: duration, curve: Curves.easeOut);
    for (final scroll in _sidewaysScrolls) {
      scroll.animateTo(0, duration: duration, curve: Curves.easeOut);
    }
    _updateToolbar();
  }

  /// Shows the toolbar when scrolling up and at both ends of the file, hides it
  /// when scrolling down, and keeps the arrows up to date.
  void _updateToolbar() {
    final controller = widget.controller;
    if (controller == null || !_scrollY.hasClients) return;
    controller.update(
      toolbarVisible: _barScroll.showsBars(
        nowShown: controller.toolbarVisible,
        offset: _y,
        start: widget.topInset,
        end: _maxY,
        byReader: _direction != ScrollDirection.idle,
      ),
      hasPreviousChange: _changeFrom(-1) != null,
      hasNextChange: _changeFrom(1) != null,
    );
  }

  bool _onUserScroll(UserScrollNotification notification) {
    if (notification.metrics.axis != Axis.vertical) return false;
    // Two fingers moving apart also count as scrolling.
    _direction = _pinching ? ScrollDirection.idle : notification.direction;
    if (_direction != ScrollDirection.idle) _currentChange = null;
    // The layout can end a scroll. It is too late then to build the toolbar.
    final isLayout =
        SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks;
    isLayout ? _updateAfterLayout() : _updateToolbar();
    return false;
  }

  // --- Change track

  List<TrackMark> _trackMarks() {
    final height = math.max(_contentHeight, _viewport.height);
    return [
      for (final (first, last, kind) in _changeParts)
        (
          top: _topOfRow(first) / height,
          bottom:
              (last < first ? _topOfRow(first) : _bottomOfRow(last)) / height,
          kind: kind,
        ),
    ];
  }

  List<TrackComment> _trackComments() {
    final height = math.max(_contentHeight, _viewport.height);
    return [
      for (final MapEntry(key: row, value: isResolved)
          in widget.comments.entries)
        (
          top: (row < 0 ? widget.topInset : _bottomOfRow(row)) / height,
          isResolved: isResolved,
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
    _draggingControl = true;
    _currentChange = null;
    _scrollY.jumpTo(
      (fraction * _contentHeight - _viewport.height / 2).clamp(0.0, _maxY),
    );
  }

  void _endControlDrag() {
    _draggingControl = false;
    _afterFrame(_onRest);
  }

  // --- Separator between the old and the new lines

  /// Its middle, from the left edge of the view.
  double get _splitX =>
      (_columnWidths.first + CodeMetrics.columnGap / 2) * _zoom;

  void _moveSplit(double split) {
    if (!_isSideBySide || _viewport.isEmpty) return _setSplit(split);
    _keepingPlace(() {
      _setSplit(split);
      _updateRows();
    });
    _updateAfterLayout();
  }

  void _dragSplitTo(double x) {
    if (_pinching) return;
    _draggingControl = true;
    _hideMenu();
    const gap = CodeMetrics.columnGap;
    setState(
      () => _moveSplit((x - gap / 2 * _zoom) / (_viewport.width - gap * _zoom)),
    );
  }

  void _endSplitDrag() {
    if (!_draggingControl) return;
    // The middle is hard to hit by hand.
    if ((_split - 0.5).abs() < 0.02) setState(() => _moveSplit(0.5));
    _endControlDrag();
    widget.onSplit?.call(_split);
  }

  // --- Geometry. "Content" is measured from the top left of the whole file.

  double get _lineHeight => _metrics!.lineHeight * _zoom;

  /// What moves a column sideways, and all of them.
  ScrollController _scrollOf(int column) =>
      _isSideBySide ? _sideScrolls[column] : _scrollX;
  List<ScrollController> get _sidewaysScrolls =>
      _isSideBySide ? _sideScrolls : [_scrollX];

  double _xOf(int column) {
    final scroll = _scrollOf(column);
    return scroll.hasClients ? scroll.offset : 0;
  }

  double get _y => _scrollY.hasClients ? _scrollY.offset : 0;

  /// The height of all insets up to the end of each segment.
  List<double>? _insetTotals;

  List<double> get _insetsUpTo => _insetTotals ??= () {
    var sum = 0.0;
    return [for (final segment in _segments) sum += _insetHeight(segment)];
  }();

  double _insetHeight(_Segment segment) =>
      segment.inset == null ? 0 : _insetHeights[segment.last] ?? 0;

  double get _contentHeight =>
      widget.topInset +
      _rows.top(_rows.length) * _lineHeight +
      _insetsUpTo.last +
      _bottomPadding;
  double get _maxY => math.max(0, _contentHeight - _viewport.height);

  double _heightOfRow(int row) => _rows.height(row) * _lineHeight;
  double _bottomOfRow(int row) => _topOfRow(row) + _heightOfRow(row);

  double _topOfRow(int row) {
    // The number of segments that end above the row.
    var low = 0, high = _segments.length;
    while (low < high) {
      final middle = (low + high) >> 1;
      if (_segments[middle].last < row) {
        low = middle + 1;
      } else {
        high = middle;
      }
    }
    final insets = low == 0 ? 0 : _insetsUpTo[low - 1];
    return widget.topInset + insets + _rows.top(row) * _lineHeight;
  }

  /// The row at a height, and how far down the row it is, from 0 to 1.
  (int, double) _lineAt(double contentY) {
    var top = widget.topInset;
    for (final segment in _segments) {
      final first = _rows.top(segment.first);
      final height =
          (_rows.top(segment.first + segment.count) - first) * _lineHeight;
      if (contentY < top + height || segment.inset == null) {
        if (_rows.length == 0) return (0, 0);
        final at = first + (contentY - top) / _lineHeight;
        final row = _rows.rowAt(at).clamp(0, _rows.length - 1);
        final fraction = (at - _rows.top(row)) / _rows.height(row);
        return (row, fraction.clamp(0.0, 1.0));
      }
      top += height;
      if (contentY < top + _insetHeight(segment)) {
        return (math.max(0, segment.last), 1);
      }
      top += _insetHeight(segment);
    }
    return (0, 0);
  }

  /// The side that a place is on: 0 for the old lines when there are two.
  int _columnAt(Offset local) => _isSideBySide && local.dx > _splitX ? 1 : 0;

  double _leftOfColumn(int column) =>
      column * (_columnWidths.first + CodeMetrics.columnGap);

  /// The edges of the selected lines on screen, which can cut off their text.
  (double, double) get _selectedColumn => !_isSideBySide
      ? (0, _viewport.width)
      : selection.column == 0
      ? (0, _splitX)
      : (_splitX, _viewport.width);

  /// Whether a place is above, below or between the lines.
  bool _isOffLines(Offset local) => _anchorAt(local).outside.abs() > 1;

  /// Whether a place is on a widget between the lines.
  bool _isOnInset(Offset local) {
    final y = _y + local.dy;
    bool isBelow(int row) {
      final top = row < 0 ? widget.topInset : _bottomOfRow(row);
      return y >= top && y < top + (_insetHeights[row] ?? 0);
    }

    return isBelow(-1) || _rows.length > 0 && isBelow(_lineAt(y).$1);
  }

  void _onTapUp(TapUpDetails details) {
    // The first finger of a quick pinch can count as a tap.
    if (_pinching) return;
    if (selection.a != null) return selection.clear();
    final onComment = widget.onComment, local = details.localPosition;
    // A tap can also only stop the code from moving.
    if (onComment == null || _wasMoving) return;
    if (_rows.length == 0 || _isOffLines(local)) return;
    final column = _columnAt(local);
    if (_anchorAt(local).x >= _metrics!.gutterWidth) return;
    final (row, _) = _lineAt(_y + local.dy);
    if (_rows.columns[column][row] != null) onComment(column, row, row);
  }

  @visibleForTesting
  CodePosition positionAt(Offset local) => _find(
    local,
    selection.column,
    (text, point) => text.getPositionForOffset(point).offset,
    (line, offset) => line.toSource(offset),
  );

  /// The start of the character at a place, rather than the closest gap
  /// between two characters.
  CodePosition _characterAt(Offset local, int column) => _find(
    local,
    column,
    (text, point) =>
        text
            .getClosestGlyphForOffset(point)
            ?.graphemeClusterCodeUnitRange
            .start ??
        0,
    (line, offset) => line.characterAt(offset),
  );

  CodePosition _find(
    Offset local,
    int column,
    int Function(TextPainter text, Offset point) offsetIn,
    int Function(CodeLine line, int offset) toSource,
  ) {
    final (row, fraction) = _lineAt(_y + local.dy);
    final line = _rows.columns[column][row];
    if (line == null) return CodePosition(row, 0);
    final part = partOf(
      line,
      (fraction * _rows.height(row)).floor().clamp(
        0,
        _rows.partsOf(line).length - 1,
      ),
      _rows,
      _cache,
    );
    final x =
        (_xOf(column) + local.dx) / _zoom -
        _leftOfColumn(column) -
        _metrics!.gutterWidth;
    final offset = offsetIn(part.text, Offset(x, _metrics!.lineHeight / 2));
    return CodePosition(row, toSource(line, part.from + offset));
  }

  /// The bottom of the caret at [position], relative to the viewport. Where a
  /// line wraps, [atEnd] places it after the text rather than on the next line.
  @visibleForTesting
  Offset caretAt(CodePosition position, {bool atEnd = false}) {
    final column = selection.column;
    final line = _rows.columns[column][position.line];
    var x = 0.0, index = 0;
    if (line != null) {
      final offset = line.toDisplay(position.offset);
      index = math.max(
        0,
        _rows
            .partsOf(line)
            .lastIndexWhere((from) => atEnd ? from < offset : from <= offset),
      );
      final part = partOf(line, index, _rows, _cache);
      x = part.text
          .getOffsetForCaret(
            TextPosition(offset: offset - part.from),
            Rect.zero,
          )
          .dx;
    }
    return Offset(
      (_leftOfColumn(column) + _metrics!.gutterWidth + x) * _zoom -
          _xOf(column),
      _topOfRow(position.line) + (index + 1) * _lineHeight - _y,
    );
  }

  // --- Pinch zoom

  /// Whether the code was moving when a finger touched it, which stops it.
  bool _wasMoving = false;

  void _onPointerDown(PointerDownEvent event) {
    _pointers[event.pointer] = event.localPosition;
    if (_pointers.length == 2 && _rows.length > 0) _startPinch();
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
    if (_pointers.length >= 2 && pinch != null) _startPinch();
    if (pinch != null && _pointers.length < 2) {
      _pinch = null;
      if ((_zoom - 1).abs() < 0.04) {
        _setZoom(1, pinch.anchor, _focus);
      }
      widget.controller?.onZoom?.call(_zoom);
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
    _measurePinch();
  }

  void _measurePinch() {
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
    final column = _columnAt(local);
    return (
      column: column,
      line: line,
      fraction: fraction,
      outside: y - _topOfRow(line) - fraction * _heightOfRow(line),
      x: (_xOf(column) + local.dx) / _zoom - _leftOfColumn(column),
    );
  }

  /// Changes the zoom so that [anchor] ends up under [focus].
  void _setZoom(double value, _Anchor anchor, Offset focus) {
    final zoom = value.clamp(CodeView.minZoom, CodeView.maxZoom);
    final resized = zoom != _zoom;
    final growth = zoom / _zoom;
    setState(() {
      _zoom = zoom;
      _updateRows();
    });
    // New offsets are only valid at the new size, so they are set without
    // notifying. The rebuild requested above draws everything at both. At the
    // same size, as at the zoom limits, nothing would be drawn again.
    void move(ScrollController scroll, double offset) =>
        resized ? scroll.position.correctPixels(offset) : scroll.jumpTo(offset);
    final anchorY =
        _topOfRow(anchor.line) +
        anchor.fraction * _heightOfRow(anchor.line) +
        anchor.outside;
    move(_scrollY, (anchorY - focus.dy).clamp(0.0, _maxY));
    for (final (column, width) in _columnWidths.indexed) {
      // The other side keeps what is at its left edge.
      final x = column == anchor.column
          ? (anchor.x + _leftOfColumn(column)) * _zoom - focus.dx
          : _xOf(column) * growth;
      final maxX = (_contentOf(column) - width) * _zoom;
      move(_scrollOf(column), x.clamp(0.0, math.max(0, maxX)));
    }
    widget.controller?.update(zoom: zoom);
    _updateAfterLayout();
  }

  @override
  void resetZoom() {
    if (_zoom == 1) return;
    final change = _isScrolling ? _currentChange : null;
    // Stops any movement, because it aims at a place at the old zoom.
    for (final scroll in [..._sidewaysScrolls, _scrollY]) {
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
      for (final scroll in _sidewaysScrolls) {
        scroll.position.correctPixels(0);
      }
    }
  }

  static const _bottomPadding = 80.0;

  /// The width at 100% zoom of the code in a column. It is more than the width
  /// of the column when that has to scroll sideways.
  double _contentOf(int column) => _wraps
      // Of two sides, lines wrap at the width of the wider one.
      ? math.min(_contentWidths[column], _columnWidths.reduce(math.max))
      : _contentWidths[column];

  /// The width of everything that scrolls sideways as one.
  double get _fullWidth => _isSideBySide
      ? _viewport.width
      : math.max(_contentOf(0) * _zoom, _viewport.width);

  // --- Selecting

  void _startWordSelection(LongPressStartDetails details) {
    if (_pinching || widget.lines.isEmpty) return;
    // A press on a comment is not meant for the code above it.
    if (_isOffLines(details.localPosition)) return;
    HapticFeedback.selectionClick();
    // The selection stays on the side where it starts.
    final column = _columnAt(details.localPosition);
    final (start, end) = selection.wordAt(
      _characterAt(details.localPosition, column),
      column: column,
    );
    selection.select(start, end, column: column);
    _beginDrag(details.localPosition, (point) {
      final position = _characterAt(point, column);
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
      const fastest = 1400.0;
      // Leaves some room between the edges of a narrow side.
      final zone = math.min(48.0, end / 3);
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
    final (left, right) = _selectedColumn;
    final horizontal =
        speed(
          point.dx - left,
          right - left,
          bounds.left - left,
          bounds.right - left,
        ) /
        2;
    bool canMove(ScrollController c, double v) =>
        v < 0 ? c.offset > 0 : v > 0 && c.offset < c.position.maxScrollExtent;
    return Offset(
      canMove(_scrollOf(selection.column), horizontal) ? horizontal : 0,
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

    move(_scrollOf(selection.column), step.dx);
    move(_scrollY, step.dy);
    _onDragTo?.call(point);
  }

  // --- Selection menu

  bool get _isScrolling => [
    ..._sidewaysScrolls,
    _scrollY,
  ].any((scroll) => scroll.position.isScrollingNotifier.value);

  /// Shows the menu if part of the selection is on screen and at rest.
  void _showMenu() {
    if (selection.isEmpty || _onDragTo != null) return;
    if (_pinching || _draggingControl || _isScrolling) return;
    final top = caretAt(selection.start).dy - _lineHeight;
    final bottom = caretAt(selection.end, atEnd: true).dy;
    if (top < _viewport.height && bottom > 0) _menu.show();
  }

  bool _onScrollEnd(ScrollEndNotification notification) {
    // The scroll position still counts as moving during this call.
    _afterFrame(_onRest);
    return false;
  }

  /// Runs when the code may have stopped moving.
  void _onRest() {
    if (_pinching || _draggingControl || _isScrolling) return;
    if (_currentChange case final change?) {
      final top = _topOfRow(_changes[change].$1) - _y;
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

  /// Opens the share sheet of the phone.
  Future<void> _share() async {
    final text = selection.text;
    selection.clear();
    await SystemChannels.platform.invokeMethod<void>('Share.invoke', text);
  }

  Widget _buildMenu(BuildContext context) {
    final area = _area.currentContext?.findRenderObject() as RenderBox?;
    if (selection.isEmpty || area == null) return const SizedBox.shrink();
    double clampY(double y) => y.clamp(0.0, area.size.height);
    final start = caretAt(selection.start);
    final end = caretAt(selection.end, atEnd: true);
    final oneLine = start.dy == end.dy;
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
              final column = selection.column;
              selection.clear();
              onComment(column, first, last);
            },
          ),
        ContextMenuButtonItem(
          type: ContextMenuButtonType.share,
          onPressed: _share,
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
          if (viewport != _viewport) {
            // The keyboard takes away room at the bottom.
            final hidesMore =
                _viewport.isEmpty || viewport.height < _viewport.height;
            final place = _startPlace;
            _startPlace = null;
            void resize() {
              _viewport = viewport;
              _updateRows();
            }

            // Lines that wrap move.
            if (_wraps && viewport.width != _viewport.width) {
              _keepingPlace(resize);
            } else {
              resize();
            }
            _updateAfterLayout();
            if (place != null) {
              _scrollY.start = _offsetOfPlace(place);
              _afterFrame(() {
                final offset = _offsetOfPlace(place);
                if ((offset - _y).abs() > 1) _scrollY.jumpTo(offset);
              });
            }
            if (hidesMore) _afterFrame(_revealFocus);
          }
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
                child: ColoredBox(color: context.codeColors.track),
              ),
              Positioned(
                top: widget.topInset,
                bottom: 0,
                right: 0,
                width: ChangeTrack.touchWidth,
                child: ChangeTrack(
                  moved: Listenable.merge([_scrollY, _layoutChanged]),
                  marks: _trackMarks,
                  comments: _trackComments,
                  window: _trackWindow,
                  onSeek: _seek,
                  onSeekEnd: _endControlDrag,
                ),
              ),
              if (_isSideBySide)
                Positioned(
                  top: 0,
                  bottom: 0,
                  left: _splitX - _Separator.touchWidth / 2,
                  width: _Separator.touchWidth,
                  child: _SharedTouch(
                    // Comments lie over it, and can scroll sideways.
                    accepts: (local) => !_isOnInset(
                      local.translate(_splitX - _Separator.touchWidth / 2, 0),
                    ),
                    child: _Separator(
                      x: _splitX,
                      onDrag: _dragSplitTo,
                      onDragEnd: _endSplitDrag,
                    ),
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
    return _BeforeTouch(
      onTouch: () => _wasMoving = _isScrolling,
      child: _buildTouchArea(viewportWidth),
    );
  }

  Widget _buildTouchArea(double viewportWidth) {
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
          // A screen reader has an action on every line instead.
          excludeFromSemantics: true,
          onTapUp: _onTapUp,
          onLongPressStart: _startWordSelection,
          onLongPressMoveUpdate: (details) => _dragTo(details.localPosition),
          onLongPressEnd: (_) => _endDrag(),
          onLongPressCancel: _endDrag,
          child: ColoredBox(
            color: context.colors.surface,
            child: _withSideScrolls(
              _SidewaysScrollbar(
                controller: widget.controller,
                bottomInset: widget.bottomInset,
                scroll: _scrollX,
                child: SingleChildScrollView(
                  controller: _scrollX,
                  scrollDirection: Axis.horizontal,
                  physics: _physics,
                  child: SizedBox(
                    width: _fullWidth,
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
                            SliverRows(
                              rows: _rows,
                              firstRow: segment.first,
                              rowCount: segment.count,
                              lineHeight: _lineHeight,
                              builder: _buildRow,
                            ),
                            if (segment.inset != null)
                              SliverToBoxAdapter(
                                key: ValueKey(segment.last),
                                child: _ReportHeight(
                                  onHeight: (h) =>
                                      _onInsetHeight(segment.last, h),
                                  child: StickyLeft(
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
      ),
    );
  }

  /// Puts an empty area over each side that scrolls sideways when it has to.
  /// The rows are drawn at its place. Other touches reach the code below.
  Widget _withSideScrolls(Widget code) {
    if (!_isSideBySide) return code;
    final widths = _columnWidths;
    return Stack(
      fit: StackFit.expand,
      children: [
        code,
        for (final (column, scroll) in _sideScrolls.indexed)
          Positioned(
            top: 0,
            bottom: 0,
            left: _leftOfColumn(column) * _zoom,
            width: widths[column] * _zoom,
            child: _SharedTouch(
              // Comments have content that scrolls sideways by itself.
              accepts: (local) => !_isOnInset(local),
              child: ExcludeSemantics(
                child: _SidewaysScrollbar(
                  controller: widget.controller,
                  bottomInset: widget.bottomInset,
                  scroll: scroll,
                  child: SingleChildScrollView(
                    controller: scroll,
                    scrollDirection: Axis.horizontal,
                    physics: _physics,
                    child: SizedBox(
                      width:
                          math.max(_contentOf(column), widths[column]) * _zoom,
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }

  void _onInsetHeight(int line, double height) {
    if (_insetHeights[line] == height) return;
    _insetHeights[line] = height;
    _insetTotals = null;
    _updateAfterLayout();
  }

  /// What lights up a row now, if anything does.
  Animation<double>? _lightOf(int row) {
    if (widget.focus case (
      final first,
      final last,
    ) when row >= first && row <= last) {
      return const AlwaysStoppedAnimation(1);
    }
    final rows = _flashed;
    return rows != null && row >= rows.$1 && row <= rows.$2 ? _flash : null;
  }

  /// What a screen reader says for a piece of a line. Nearly every line is in
  /// one piece.
  String _spoken(CodeLine line, RowPiece piece) {
    final parts = _rows.partsOf(line);
    if (parts.length <= CodeRows.pieceHeight) {
      return piece.first == 0 ? line.text : '';
    }
    int start(int part) =>
        part < parts.length ? parts[part] : line.display.length;
    return line.display.substring(start(piece.first), start(piece.end));
  }

  Widget _buildRow(RowPiece piece) => Semantics(
    // Unchanged lines are the same on both sides.
    label: {
      for (final lines in _rows.columns)
        if (lines[piece.row] case final line?)
          switch (line.kind) {
            LineKind.context => _spoken(line, piece),
            LineKind.added => 'Added: ${_spoken(line, piece)}',
            LineKind.removed => 'Removed: ${_spoken(line, piece)}',
          },
    }.join('\n'),
    customSemanticsActions: {
      if (widget.onComment case final onComment?)
        const CustomSemanticsAction(label: 'Comment on this line'): () =>
            onComment(
              widget.lines[piece.row] == null ? 0 : _rows.columns.length - 1,
              piece.row,
              piece.row,
            ),
    },
    child: CustomPaint(
      size: Size.infinite,
      painter: CodeRowPainter(
        piece: piece,
        rows: _rows,
        zoom: _zoom,
        cache: _cache,
        selection: selection,
        tintChanges: widget.tintChanges,
        split: _split,
        sideScrolls: _isSideBySide ? _sideScrolls : const [],
        flash: _lightOf(piece.row),
      ),
    ),
  );
}

/// A spot in the code, independent of zoom. `outside` is how many pixels it is
/// below the line, inside a comment for example, or above the first line. `x`
/// counts from the left edge of the column.
typedef _Anchor = ({
  int column,
  int line,
  double fraction,
  double outside,
  double x,
});

/// What is at the top of the view, to find it again among other lines: the
/// number of the removed line that is there, if it is one, and of the first line
/// from there on that is in the changed file. `fraction` is how far down its row
/// the top is, `outside` is how many pixels it is below that row, inside a
/// comment for example, and `distance` leads to the line in the changed file.
typedef _Place = ({
  int? removed,
  int? now,
  double fraction,
  double outside,
  double distance,
});

/// Can start at an offset that is known only when it is first laid out.
class _StartingScrollController extends ScrollController {
  double start = 0;

  @override
  double get initialScrollOffset => start;
}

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

/// Stays above the bar at the bottom.
class _SidewaysScrollbar extends StatelessWidget {
  const _SidewaysScrollbar({
    required this.controller,
    required this.bottomInset,
    required this.scroll,
    required this.child,
  });

  final CodeViewController? controller;
  final double bottomInset;
  final ScrollController scroll;
  final Widget child;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([controller]),
    child: child,
    builder: (_, child) => SidewaysScrollbar(
      scroll: scroll,
      bottomInset: controller?.toolbarVisible ?? false ? bottomInset : 0,
      child: child!,
    ),
  );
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

/// Tells about a touch before anything reacts to it.
class _BeforeTouch extends SingleChildRenderObjectWidget {
  const _BeforeTouch({required this.onTouch, super.child});

  final VoidCallback onTouch;

  @override
  _RenderBeforeTouch createRenderObject(BuildContext context) =>
      _RenderBeforeTouch(onTouch);

  @override
  void updateRenderObject(BuildContext context, _RenderBeforeTouch object) =>
      object.onTouch = onTouch;
}

class _RenderBeforeTouch extends RenderProxyBox {
  _RenderBeforeTouch(this.onTouch);

  VoidCallback onTouch;

  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) {
    onTouch();
    return super.hitTest(result, position: position);
  }
}

/// Receives touches together with what lies below it.
class _SharedTouch extends SingleChildRenderObjectWidget {
  const _SharedTouch({required this.accepts, super.child});

  /// Leaves other places to what lies below.
  final bool Function(Offset local) accepts;

  @override
  _RenderSharedTouch createRenderObject(BuildContext context) =>
      _RenderSharedTouch(accepts);

  @override
  void updateRenderObject(BuildContext context, _RenderSharedTouch object) =>
      object.accepts = accepts;
}

class _RenderSharedTouch extends RenderProxyBox {
  _RenderSharedTouch(this.accepts);

  bool Function(Offset local) accepts;

  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) {
    if (accepts(position)) super.hitTest(result, position: position);
    // Lets the search for what was touched go on.
    return false;
  }
}

/// Moves the border between the old and the new lines when dragged sideways.
/// Other touches still reach the code.
class _Separator extends StatefulWidget {
  const _Separator({
    required this.x,
    required this.onDrag,
    required this.onDragEnd,
  });

  static const touchWidth = 48.0;

  final double x;

  /// Called with the new [x].
  final ValueChanged<double> onDrag;
  final VoidCallback onDragEnd;

  @override
  State<_Separator> createState() => _SeparatorState();
}

class _SeparatorState extends State<_Separator> {
  /// How far the finger is from the separator. Null when it is not dragged.
  double? _distance;

  void _end() {
    if (_distance == null) return;
    _distance = null;
    widget.onDragEnd();
  }

  @override
  Widget build(BuildContext context) => GestureDetector(
    behavior: HitTestBehavior.translucent,
    excludeFromSemantics: true,
    // Follows the finger from where it went down.
    dragStartBehavior: DragStartBehavior.down,
    onHorizontalDragStart: (details) =>
        _distance = details.globalPosition.dx - widget.x,
    onHorizontalDragUpdate: (details) =>
        widget.onDrag(details.globalPosition.dx - _distance!),
    onHorizontalDragEnd: (_) => _end(),
    onHorizontalDragCancel: _end,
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
        final caret = view.caretAt(mine, atEnd: !isStart);
        final (left, right) = view._selectedColumn;
        final visible =
            caret.dx >= left - 1 &&
            caret.dx <= right + 1 &&
            caret.dy >= 0 &&
            caret.dy <= view._viewport.height + 1;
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
