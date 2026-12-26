import 'dart:async';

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
    color: AppColors.ink,
    textStyle: Theme.of(
      context,
    ).textTheme.bodyMedium!.copyWith(color: AppColors.surface),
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

  Widget _title(double size) => Text(
    title,
    maxLines: 1,
    overflow: TextOverflow.ellipsis,
    style: _titleStyle.copyWith(fontSize: size),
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
            color: AppColors.onInkMuted,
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
    this.color = AppColors.surface,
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
                padding: EdgeInsets.symmetric(horizontal: isTight ? 8 : 10),
                child: Text(
                  label,
                  maxLines: 1,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: index == selected
                        ? AppColors.ink
                        : AppColors.surface,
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
        color: AppColors.inkRaised,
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

/// A bar over the content that slides away over an edge, to leave more room.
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
      final isVisible = this.isVisible();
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
  /// The open screens that hide the status bar. One can lie over another, and
  /// closing it must not bring the bar back for the one below.
  static final _hiding = <_ToolbarScreenState>{};

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final size = MediaQuery.sizeOf(context);
    _hideStatusBar(size.width > size.height);
  }

  @override
  void dispose() {
    _hideStatusBar(false);
    super.dispose();
  }

  void _hideStatusBar(bool hide) {
    final wasHidden = _hiding.isNotEmpty;
    hide ? _hiding.add(this) : _hiding.remove(this);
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

  @override
  Widget build(BuildContext context) => AnnotatedRegion<SystemUiOverlayStyle>(
    value: SystemUiOverlayStyle.light.copyWith(
      systemNavigationBarIconBrightness: Brightness.dark,
    ),
    child: Scaffold(
      backgroundColor: widget.backgroundColor,
      bottomNavigationBar: switch (widget.bottomBar) {
        null => null,
        final bar => Material(
          color: AppColors.surface,
          shape: const Border(top: BorderSide(color: AppColors.divider)),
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
            color: AppColors.ink,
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
