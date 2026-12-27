import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../app/theme.dart';
import 'code_colors.dart';
import 'code_document.dart';
import 'code_rows.dart';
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

  /// Between the old and the new lines when they are side by side.
  static const columnGap = 2.0;

  /// The width of each column when they share [width]. The first of two gets
  /// the share [split] of it.
  static List<double> columnWidths(double width, int count, double split) =>
      count == 1
      ? [width]
      : [(width - columnGap) * split, (width - columnGap) * (1 - split)];

  final double fontSize;
  late final double charWidth;
  late final double lineHeight;
  late final double numberWidth;

  /// Line number, change bar and the + or − sign.
  late final double gutterWidth;

  TextStyle get style => TextStyle(
    fontFamily: AppFonts.code,
    fontSize: fontSize,
    fontFeatures: AppFonts.codeFeatures,
  );

  /// Wide enough for the longest line.
  double contentWidth(List<CodeLine?> lines) {
    final longest = lines.fold(0, (n, l) => math.max(n, l?.columns ?? 0));
    return gutterWidth + charWidth * (longest + 3);
  }

  /// How many characters fit beside the line numbers in a column of [width].
  int partWidth(double width) =>
      math.max(2, ((width - gutterWidth) / charWidth - 0.5).floor());
}

/// Laid-out text of the lines on screen and just around it, in its colours.
class CodeLayoutCache {
  CodeLayoutCache(this.metrics, this.colors);

  static const _limit = 1000;

  final CodeMetrics metrics;
  final CodeColors colors;
  final _texts = <(CodeLine, int, int), TextPainter>{};
  final _gutters = <String, TextPainter>{};

  /// The text between two offsets in [CodeLine.display].
  TextPainter text(CodeLine line, int from, int to) =>
      _get(_texts, (line, from, to), () => _textSpan(line, from, to));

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

  TextSpan _textSpan(CodeLine line, int from, int to) {
    final style = metrics.style.copyWith(color: colors.app.ink);
    if (line.kind == LineKind.removed) {
      return TextSpan(
        text: line.display.substring(from, to),
        style: style.copyWith(color: colors.removedText),
      );
    }
    final children = <TextSpan>[];
    var at = from;
    void add(int end, [Color? color]) {
      end = math.min(end, to);
      if (end <= at) return;
      children.add(
        TextSpan(
          text: line.display.substring(at, end),
          style: color == null ? null : TextStyle(color: color),
        ),
      );
      at = end;
    }

    // The spans of a very long line are many, so the first one is found by
    // halving.
    final spans = line.spans;
    var low = 0, high = spans.length;
    while (low < high) {
      final middle = (low + high) >> 1;
      if (line.toDisplay(spans[middle].end) <= from) {
        low = middle + 1;
      } else {
        high = middle;
      }
    }
    for (final span in spans.skip(low)) {
      if (at >= to) break;
      add(line.toDisplay(span.start));
      add(line.toDisplay(span.end), colors.forScope(span.scope));
    }
    add(to);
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

/// A part of a line, laid out.
typedef CodePart = ({int from, int to, TextPainter text});

/// The part of [line] that is [index] lines of text below its top.
CodePart partOf(
  CodeLine line,
  int index,
  CodeRows rows,
  CodeLayoutCache cache,
) {
  final starts = rows.partsOf(line);
  final from = starts[index];
  final to = index + 1 < starts.length
      ? starts[index + 1]
      : line.display.length;
  return (from: from, to: to, text: cache.text(line, from, to));
}

/// Draws one row: change bar, line number, + or − sign and code. Side by side,
/// it does so for the old and the new line. Only a piece of the row is drawn if
/// it is very tall.
class CodeRowPainter extends CustomPainter {
  CodeRowPainter({
    required this.piece,
    required this.rows,
    required this.zoom,
    required this.cache,
    required this.selection,
    required this.tintChanges,
    this.split = 0.5,
    this.sideScrolls = const [],
    this.flash,
  }) : super(repaint: Listenable.merge([selection, ...sideScrolls, ?flash]));

  final RowPiece piece;
  final CodeRows rows;
  final double zoom;
  final CodeLayoutCache cache;
  final CodeSelectionController selection;

  /// Whether changed lines have a coloured background and a sign.
  final bool tintChanges;

  /// The share of the width that the old line gets in side by side.
  final double split;

  /// How far each side is scrolled sideways in side by side.
  final List<ScrollController> sideScrolls;

  /// How strongly the row is highlighted now, from 0 to 1.
  final Animation<double>? flash;

  /// [color], or closer to yellow while the row is highlighted.
  Color _lit(Color color) =>
      Color.lerp(color, AppColors.beak, _colors.flash * (flash?.value ?? 0))!;

  int get index => piece.row;
  CodeMetrics get _metrics => cache.metrics;
  CodeColors get _colors => cache.colors;

  @override
  void paint(Canvas canvas, Size size) {
    final columns = rows.columns;
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    canvas.scale(zoom);
    canvas.translate(0, -piece.first * _metrics.lineHeight);
    const gap = CodeMetrics.columnGap;
    final width = size.width / zoom;
    final widths = CodeMetrics.columnWidths(width, columns.length, split);
    // A little extra height hides hairlines between lines at odd zoom levels.
    final height = rows.height(index) * _metrics.lineHeight + 1;
    if (columns.length > 1) {
      canvas.drawRect(
        Rect.fromLTWH(widths.first, 0, gap, height),
        Paint()..color = _colors.app.divider,
      );
    }
    for (final (column, columnWidth) in widths.indexed) {
      canvas.save();
      canvas.translate(column * (widths.first + gap), 0);
      canvas.clipRect(Rect.fromLTWH(0, 0, columnWidth, height));
      final x = sideScrolls.isEmpty ? 0 : sideScrolls[column].offset / zoom;
      canvas.translate(-x.toDouble(), 0);
      _paintLine(canvas, Size(columnWidth + x, height), column);
      canvas.restore();
    }
    canvas.restore();
  }

  void _paintLine(Canvas canvas, Size size, int column) {
    final line = rows.columns[column][index];
    final paint = Paint();
    if (line == null) {
      canvas.drawRect(
        Offset.zero & size,
        paint..color = _lit(_colors.app.ground),
      );
      return;
    }
    final metrics = _metrics;
    final height = metrics.lineHeight;
    final tint = tintChanges ? line.kind : LineKind.context;

    paint.color = _lit(switch (tint) {
      LineKind.context => _colors.app.surface,
      LineKind.added => _colors.app.addedGround,
      LineKind.removed => _colors.app.removedGround,
    });
    canvas.drawRect(Offset.zero & size, paint);

    final range = selection.column == column ? selection.rangeIn(index) : null;
    final parts = rows.partsOf(line).length;
    for (var i = piece.first; i < math.min(piece.end, parts); i++) {
      final part = partOf(line, i, rows, cache);
      final top = i * height;
      void fill(int start, int end, Color color, {bool continues = false}) {
        paint.color = color;
        for (final (left, right) in _edges(
          part,
          line.toDisplay(start),
          line.toDisplay(end),
          continues: continues && i == parts - 1,
        )) {
          canvas.drawRect(
            Rect.fromLTRB(
              metrics.gutterWidth + left,
              top,
              metrics.gutterWidth + right,
              top + height,
            ),
            paint,
          );
        }
      }

      if (tint == LineKind.added) {
        for (final (:start, :end) in line.newParts) {
          fill(start, end, _lit(_colors.newPart));
        }
      }
      if (range != null) {
        fill(
          range.start,
          range.end,
          _colors.selection,
          continues: range.continues,
        );
      }
      part.text.paint(
        canvas,
        Offset(metrics.gutterWidth, top + (height - part.text.height) / 2),
      );
    }

    final hasConflict = line.conflict != null;
    paint.color = hasConflict
        ? AppColors.beak
        : _lit(switch (tint) {
            LineKind.context => _colors.gutter,
            LineKind.added => _colors.addedGutter,
            LineKind.removed => _colors.removedGutter,
          });
    canvas.drawRect(
      Rect.fromLTWH(0, 0, metrics.numberWidth, size.height),
      paint,
    );
    if (line.kind != LineKind.context) {
      final added = line.kind == LineKind.added;
      paint.color = added ? _colors.addedMark : _colors.removedMark;
      canvas.drawRect(
        Rect.fromLTWH(0, 0, CodeMetrics.barWidth, size.height),
        paint,
      );
      if (tintChanges) {
        final sign = cache.gutter(
          added ? '+' : '−',
          added ? _colors.app.added : _colors.app.removed,
        );
        sign.paint(
          canvas,
          Offset(
            metrics.numberWidth + metrics.charWidth * 0.2,
            (height - sign.height) / 2,
          ),
        );
      }
    }
    paint.color = _colors.removedMark;
    final removed = Rect.fromLTWH(0, 0, metrics.numberWidth, 2.5);
    if (line.removedAbove) canvas.drawRect(removed, paint);
    if (line.removedBelow) {
      canvas.drawRect(removed.translate(0, size.height - 3.5), paint);
    }
    if (line.number case final number?) {
      final label = cache.gutter(
        '$number',
        hasConflict ? AppColors.onBright : _colors.number,
      );
      label.paint(
        canvas,
        Offset(
          metrics.numberWidth - metrics.charWidth / 2 - label.width,
          (height - label.height) / 2,
        ),
      );
    }
  }

  /// The left and right edges of the text between two offsets. There can be
  /// several, because Hebrew and Arabic text runs from right to left within the
  /// line.
  List<(double, double)> _edges(
    CodePart part,
    int start,
    int end, {
    required bool continues,
  }) {
    final (:from, :to, :text) = part;
    if (start > to || end < from) return const [];
    final boxes = text.getBoxesForSelection(
      TextSelection(
        baseOffset: math.max(start, from) - from,
        extentOffset: math.min(end, to) - from,
      ),
    );
    final edges = <(double, double)>[];
    void add(double left, double right) {
      // Joining parts that touch avoids visible seams between them.
      if (edges.isNotEmpty && (edges.last.$2 - left).abs() < 0.5) {
        edges.last = (edges.last.$1, right);
      } else {
        edges.add((left, right));
      }
    }

    for (final box in boxes) {
      add(box.left, box.right);
    }
    // Half a character past the end shows that the line break is selected.
    if (continues) add(text.width, text.width + _metrics.charWidth / 2);
    return edges;
  }

  @override
  bool shouldRepaint(CodeRowPainter old) =>
      old.zoom != zoom ||
      old.rows != rows ||
      old.piece != piece ||
      old.cache != cache ||
      old.split != split ||
      old.sideScrolls != sideScrolls ||
      old.flash != flash ||
      old.tintChanges != tintChanges;
}
