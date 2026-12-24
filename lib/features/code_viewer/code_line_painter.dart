import 'package:flutter/material.dart';

import '../../app/theme.dart';
import 'code_colors.dart';
import 'code_document.dart';
import 'code_selection.dart';

/// Sizes at 100% zoom. Zoom scales the canvas, so text is laid out only once.
class CodeMetrics {
  CodeMetrics({required this.fontSize, required int highestNumber}) {
    final probe = TextPainter(
      text: TextSpan(text: '0' * 20, style: style),
      textDirection: TextDirection.ltr,
    )..layout();
    charWidth = probe.width / 20;
    probe.dispose();
    lineHeight = (fontSize * 1.55).roundToDouble();
    numberWidth = barWidth + charWidth * ('$highestNumber'.length + 1);
    gutterWidth = numberWidth + charWidth * 1.5;
  }

  static const barWidth = 4.0;

  final double fontSize;
  late final double charWidth;
  late final double lineHeight;
  late final double numberWidth;

  /// Line number, change bar and the + or − sign.
  late final double gutterWidth;

  TextStyle get style => TextStyle(
    fontFamily: AppFonts.code,
    fontSize: fontSize,
    color: CodeColors.text,
    // The font can merge characters, such as <= into one sign. A review needs
    // to show exactly what was typed.
    fontFeatures: const [
      FontFeature.disable('calt'),
      FontFeature.disable('liga'),
    ],
  );

  /// Wide enough for the longest line. Characters outside Latin scripts can be
  /// up to two columns wide.
  double contentWidth(List<CodeLine> lines) {
    var longest = 0;
    for (final line in lines) {
      var columns = line.display.length;
      for (final unit in line.display.codeUnits) {
        if (unit > 0x1100) columns++;
      }
      if (columns > longest) longest = columns;
    }
    return gutterWidth + charWidth * (longest + 3);
  }
}

/// Laid-out text of the lines on screen and just around it.
class CodeLayoutCache {
  CodeLayoutCache(this.metrics);

  static const _limit = 400;

  final CodeMetrics metrics;
  final _texts = <CodeLine, TextPainter>{};
  final _gutters = <String, TextPainter>{};

  TextPainter text(CodeLine line) => _get(_texts, line, () => _textSpan(line));

  TextPainter gutter(String label, Color color) => _get(
    _gutters,
    '$label/${color.toARGB32()}',
    () => TextSpan(
      text: label,
      style: metrics.style.copyWith(color: color),
    ),
  );

  TextPainter _get<K>(
    Map<K, TextPainter> cache,
    K key,
    TextSpan Function() span,
  ) {
    // Removing and adding again keeps the least recently used entry first.
    final painter =
        cache.remove(key) ??
        (TextPainter(
          text: span(),
          textDirection: TextDirection.ltr,
          maxLines: 1,
        )..layout());
    cache[key] = painter;
    if (cache.length > _limit) cache.remove(cache.keys.first)!.dispose();
    return painter;
  }

  TextSpan _textSpan(CodeLine line) {
    final style = metrics.style;
    if (line.kind == CodeLineKind.removed) {
      return TextSpan(
        text: line.display,
        style: style.copyWith(color: CodeColors.removedText),
      );
    }
    final children = <TextSpan>[];
    var at = 0;
    void add(int end, [Color? color]) {
      if (end <= at) return;
      children.add(
        TextSpan(
          text: line.display.substring(at, end),
          style: color == null ? null : TextStyle(color: color),
        ),
      );
      at = end;
    }

    for (final span in line.spans) {
      add(line.toDisplay(span.start));
      add(line.toDisplay(span.end), span.color);
    }
    add(line.display.length);
    return TextSpan(style: style, children: children);
  }

  void dispose() {
    for (final painter in [..._texts.values, ..._gutters.values]) {
      painter.dispose();
    }
    _texts.clear();
    _gutters.clear();
  }
}

/// Draws one line: change bar, line number, + or − sign and code.
class CodeLinePainter extends CustomPainter {
  CodeLinePainter({
    required this.index,
    required this.line,
    required this.zoom,
    required this.cache,
    required this.selection,
  }) : super(repaint: selection);

  final int index;
  final CodeLine line;
  final double zoom;
  final CodeLayoutCache cache;
  final CodeSelectionController selection;

  @override
  void paint(Canvas canvas, Size size) {
    final metrics = cache.metrics;
    final height = metrics.lineHeight;
    final width = size.width / zoom;
    final changed = line.kind != CodeLineKind.context;
    final added = line.kind == CodeLineKind.added;
    final paint = Paint();

    canvas.save();
    canvas.clipRect(Offset.zero & size);
    canvas.scale(zoom);

    paint.color = switch (line.kind) {
      CodeLineKind.context => AppColors.surface,
      CodeLineKind.added => AppColors.addedGround,
      CodeLineKind.removed => AppColors.removedGround,
    };
    // A little extra height hides hairlines between lines at odd zoom levels.
    canvas.drawRect(Rect.fromLTWH(0, 0, width, height + 1), paint);

    final text = cache.text(line);
    final range = selection.rangeIn(index);
    if (range != null) {
      paint.color = CodeColors.selection;
      for (final (left, right) in _selected(text, range)) {
        canvas.drawRect(
          Rect.fromLTRB(
            metrics.gutterWidth + left,
            0,
            metrics.gutterWidth + right,
            height,
          ),
          paint,
        );
      }
    }
    text.paint(canvas, Offset(metrics.gutterWidth, (height - text.height) / 2));

    paint.color = switch (line.kind) {
      CodeLineKind.context => CodeColors.gutter,
      CodeLineKind.added => CodeColors.addedGutter,
      CodeLineKind.removed => CodeColors.removedGutter,
    };
    canvas.drawRect(
      Rect.fromLTWH(0, 0, metrics.numberWidth, height + 1),
      paint,
    );
    if (changed) {
      paint.color = added ? CodeColors.addedMark : CodeColors.removedMark;
      canvas.drawRect(
        Rect.fromLTWH(0, 0, CodeMetrics.barWidth, height + 1),
        paint,
      );
      final sign = cache.gutter(
        added ? '+' : '−',
        added ? AppColors.added : AppColors.removed,
      );
      sign.paint(
        canvas,
        Offset(
          metrics.numberWidth + metrics.charWidth * 0.2,
          (height - sign.height) / 2,
        ),
      );
    }
    if (line.number case final number?) {
      final label = cache.gutter('$number', CodeColors.number);
      label.paint(
        canvas,
        Offset(
          metrics.numberWidth - metrics.charWidth / 2 - label.width,
          (height - label.height) / 2,
        ),
      );
    }
    canvas.restore();
  }

  /// The left and right edges of the selected parts. There can be several,
  /// because Hebrew and Arabic text runs from right to left within the line.
  List<(double, double)> _selected(
    TextPainter text,
    ({int start, int end, bool continues}) range,
  ) {
    final boxes = text.getBoxesForSelection(
      TextSelection(
        baseOffset: line.toDisplay(range.start),
        extentOffset: line.toDisplay(range.end),
      ),
    );
    final parts = <(double, double)>[];
    void add(double left, double right) {
      // Joining parts that touch avoids visible seams between them.
      if (parts.isNotEmpty && (parts.last.$2 - left).abs() < 0.5) {
        parts.last = (parts.last.$1, right);
      } else {
        parts.add((left, right));
      }
    }

    for (final box in boxes) {
      add(box.left, box.right);
    }
    // Half a character past the end shows that the line break is selected.
    if (range.continues) add(text.width, text.width + _breakWidth);
    return parts;
  }

  double get _breakWidth => cache.metrics.charWidth / 2;

  @override
  bool shouldRepaint(CodeLinePainter old) =>
      old.zoom != zoom ||
      old.line != line ||
      old.index != index ||
      old.cache != cache;
}
