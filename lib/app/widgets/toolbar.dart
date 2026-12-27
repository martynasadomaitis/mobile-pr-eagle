import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme.dart';

/// A compact bar with a title, buttons and maybe a second row below them.
class Toolbar extends StatelessWidget {
  const Toolbar({
    super.key,
    required this.title,
    this.subtitle,
    this.shrinksTitle = false,
    this.actions = const [],
    this.secondRow,
  });

  static const rowHeight = 40.0;
  static const _titleSize = 15.0;

  /// Smaller text would be hard to read.
  static const _smallestTitle = 11.0;

  final String title;
  final Widget? subtitle;

  /// Whether a title that does not fit gets smaller, before it is cut off.
  final bool shrinksTitle;
  final List<Widget> actions;
  final Widget? secondRow;

  @override
  Widget build(BuildContext context) => Material(
    color: context.colors.bar,
    textStyle: Theme.of(
      context,
    ).textTheme.bodyMedium!.copyWith(color: AppColors.onBar),
    child: SafeArea(
      top: false,
      bottom: false,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            height: rowHeight,
            child: Row(
              children: [
                if (Navigator.canPop(context))
                  ToolbarButton(
                    icon: Icons.arrow_back,
                    tooltip: 'Back',
                    onPressed: () => Navigator.maybePop(context),
                  )
                else
                  const SizedBox(width: 12),
                Expanded(child: _titles()),
                ...actions,
              ],
            ),
          ),
          if (secondRow case final secondRow?)
            Container(
              height: rowHeight,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Align(child: secondRow),
            ),
        ],
      ),
    ),
  );

  Widget _title(double size) => Semantics(
    header: true,
    child: Text(
      title,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: _titleStyle.copyWith(fontSize: size),
    ),
  );

  static const _titleStyle = TextStyle(
    fontSize: _titleSize,
    height: 1.2,
    fontWeight: FontWeight.w600,
  );

  /// The largest size at which the title fits in [width]. Tries them, because
  /// neither the space between letters nor large text on Android gets smaller
  /// evenly.
  double _titleSizeFor(BuildContext context, double width) {
    var style = DefaultTextStyle.of(context).style.merge(_titleStyle);
    if (MediaQuery.boldTextOf(context)) {
      style = style.copyWith(fontWeight: FontWeight.bold);
    }
    final text = TextPainter(
      textDirection: TextDirection.ltr,
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
    );
    var size = _titleSize;
    for (; size > _smallestTitle; size -= 0.5) {
      text
        ..text = TextSpan(
          text: title,
          style: style.copyWith(fontSize: size),
        )
        ..layout();
      if (text.width <= width) break;
    }
    text.dispose();
    return size;
  }

  Widget _titles() => Column(
    mainAxisAlignment: MainAxisAlignment.center,
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      if (shrinksTitle)
        LayoutBuilder(
          builder: (context, box) =>
              _title(_titleSizeFor(context, box.maxWidth)),
        )
      else
        _title(_titleSize),
      if (subtitle case final subtitle?)
        DefaultTextStyle.merge(
          style: const TextStyle(
            fontSize: 11,
            height: 1.2,
            color: AppColors.onBarMuted,
          ),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          child: subtitle,
        ),
    ],
  );
}

class ToolbarButton extends StatelessWidget {
  const ToolbarButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.color = AppColors.onBar,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;
  final Color color;

  @override
  Widget build(BuildContext context) => IconButton(
    icon: Icon(icon, size: 21),
    tooltip: tooltip,
    onPressed: onPressed,
    color: color,
    disabledColor: color.withAlpha(0x59),
    padding: EdgeInsets.zero,
    constraints: const BoxConstraints.tightFor(
      width: 42,
      height: Toolbar.rowHeight,
    ),
    style: const ButtonStyle(tapTargetSize: MaterialTapTargetSize.shrinkWrap),
  );
}

/// A choice between a few views, such as the tabs of a screen.
class ToolbarTabs extends StatelessWidget {
  const ToolbarTabs(
    this.labels, {
    super.key,
    required this.selected,
    required this.onSelected,
    this.fillsRow = false,
    this.isTight = false,
  });

  final List<String> labels;
  final int selected;
  final ValueChanged<int> onSelected;

  /// Whether to share the whole width, rather than take only what is needed.
  final bool fillsRow;

  /// Whether there is little room for the labels.
  final bool isTight;

  @override
  Widget build(BuildContext context) {
    final tabs = [
      for (final (index, label) in labels.indexed)
        Semantics(
          button: true,
          selected: index == selected,
          child: Material(
            color: index == selected ? AppColors.beak : Colors.transparent,
            borderRadius: BorderRadius.circular(6),
            child: InkWell(
              borderRadius: BorderRadius.circular(6),
              onTap: () => onSelected(index),
              child: Container(
                height: 28,
                alignment: Alignment.center,
                padding: EdgeInsets.symmetric(
                  horizontal: !isTight
                      ? 10
                      : labels.length > 3
                      ? 6
                      : 8,
                ),
                child: Text(
                  label,
                  maxLines: 1,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: index == selected
                        ? AppColors.onBright
                        : AppColors.onBar,
                  ),
                ),
              ),
            ),
          ),
        ),
    ];
    return Container(
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        color: context.colors.barRaised,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: fillsRow ? MainAxisSize.max : MainAxisSize.min,
        children: fillsRow
            ? [for (final tab in tabs) Expanded(child: tab)]
            : tabs,
      ),
    );
  }
}

/// Decides whether the bars over a list show, from how far the reader scrolls.
/// Small movements, such as those of a resting finger, change nothing.
class BarScroll {
  static const _hideAfter = 24.0;

  /// Longer, because the bars then cover what the reader is looking at.
  static const _showAfter = 72.0;

  /// The furthest place since the bars last changed. The distance back from it
  /// counts.
  double? _from;
  double? _last;

  /// Starts again, for another list.
  void reset() => _from = _last = null;

  /// Whether the bars show now that the list is at [offset] out of [end]. They
  /// always do down to [start], where nothing would be in their place, and at
  /// the end. Without [byReader], as when a button moves the list, they stay as
  /// they are.
  bool showsBars({
    required bool nowShown,
    required double offset,
    required double start,
    required double end,
    required bool byReader,
  }) {
    final moved = offset - (_last ?? offset);
    _last = offset;
    if (offset <= start || offset >= end - 1) {
      _from = math.max(offset, start);
      return true;
    }
    final from = _from ?? offset;
    if (!byReader) {
      _from = from + moved;
      return nowShown;
    }
    if (nowShown) {
      _from = math.min(from, offset);
      // This close to the end, they would soon return.
      if (offset - _from! < _hideAfter || end - offset < _showAfter) {
        return true;
      }
    } else {
      _from = math.max(from, offset);
      if (_from! - offset < _showAfter) return false;
    }
    _from = offset;
    return !nowShown;
  }
}

/// A bar over the content that slides away over an edge, to leave more room. It
/// stays for a screen reader, whose user could not find it otherwise.
class SlidingBar extends StatelessWidget {
  const SlidingBar({
    super.key,
    required this.changes,
    required this.isVisible,
    this.edge = AxisDirection.up,
    required this.child,
  });

  /// Notifies when [isVisible] may have changed.
  final Listenable changes;
  final ValueGetter<bool> isVisible;

  /// Either up or down.
  final AxisDirection edge;
  final Widget child;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: changes,
    child: child,
    builder: (context, child) {
      final isVisible =
          this.isVisible() || MediaQuery.accessibleNavigationOf(context);
      return ExcludeSemantics(
        excluding: !isVisible,
        child: IgnorePointer(
          ignoring: !isVisible,
          child: AnimatedSlide(
            offset: Offset(
              0,
              isVisible ? 0 : (edge == AxisDirection.up ? -1 : 1),
            ),
            duration: const Duration(milliseconds: 180),
            curve: Curves.easeOut,
            child: child,
          ),
        ),
      );
    },
  );
}

/// The phone's own bar at the top.
abstract final class StatusBar {
  /// The open screens that hide it. One can lie over another, and closing it
  /// must not bring the bar back for the one below.
  static final _hiding = <Object>{};

  /// Hides it until [screen] releases it.
  static void hide(Object screen) => _change(() => _hiding.add(screen));

  static void release(Object screen) => _change(() => _hiding.remove(screen));

  static void _change(VoidCallback change) {
    final wasHidden = _hiding.isNotEmpty;
    change();
    final isHidden = _hiding.isNotEmpty;
    if (isHidden == wasHidden) return;
    unawaited(
      SystemChrome.setEnabledSystemUIMode(
        SystemUiMode.manual,
        overlays: isHidden
            ? const [SystemUiOverlay.bottom]
            : SystemUiOverlay.values,
      ),
    );
  }
}

/// A screen with a toolbar that lies over its content. On a phone held sideways
/// it hides the phone's status bar, to leave more room.
class ToolbarScreen extends StatefulWidget {
  const ToolbarScreen({
    super.key,
    required this.toolbar,
    required this.backgroundColor,
    this.bottomBar,
    required this.child,
  });

  final Widget? toolbar;
  final Color backgroundColor;

  /// Stays below the content and above the keyboard.
  final Widget? bottomBar;

  /// Has to leave room at the top for the toolbar.
  final Widget child;

  @override
  State<ToolbarScreen> createState() => _ToolbarScreenState();
}

class _ToolbarScreenState extends State<ToolbarScreen> {
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final size = MediaQuery.sizeOf(context);
    size.width > size.height ? StatusBar.hide(this) : StatusBar.release(this);
  }

  @override
  void dispose() {
    StatusBar.release(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnnotatedRegion<SystemUiOverlayStyle>(
    value: context.phoneBars,
    child: Scaffold(
      backgroundColor: widget.backgroundColor,
      bottomNavigationBar: switch (widget.bottomBar) {
        null => null,
        final bar => Material(
          color: context.colors.surface,
          shape: Border(top: BorderSide(color: context.colors.divider)),
          child: Padding(
            padding: EdgeInsets.only(
              bottom: MediaQuery.viewInsetsOf(context).bottom,
            ),
            child: SafeArea(top: false, child: bar),
          ),
        ),
      },
      body: Column(
        children: [
          // Stays behind the status bar when the toolbar hides.
          Container(
            color: context.colors.bar,
            height: MediaQuery.paddingOf(context).top,
          ),
          Expanded(
            child: ClipRect(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  widget.child,
                  if (widget.toolbar case final toolbar?)
                    Align(
                      alignment: Alignment.topCenter,
                      child: MediaQuery.withClampedTextScaling(
                        // Rows of a fixed height leave no room for more.
                        maxScaleFactor: 1.2,
                        child: toolbar,
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    ),
  );
}
