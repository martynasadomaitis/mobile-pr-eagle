import 'dart:ui' show Color;

enum CodeLineKind { context, added, removed }

/// A coloured part of a line. Offsets count characters of the source text.
class CodeSpan {
  const CodeSpan(this.start, this.end, this.color);

  final int start;
  final int end;
  final Color color;
}

/// One line of code as it appears in the viewer.
class CodeLine {
  CodeLine(
    this.text, {
    this.number,
    this.kind = CodeLineKind.context,
    this.spans = const [],
  });

  static const _tabWidth = 4;

  /// The source text, without a line break. This is what gets copied.
  final String text;
  final int? number;
  final CodeLineKind kind;
  final List<CodeSpan> spans;

  /// Characters that are invisible, or that hide or reorder the text around
  /// them.
  static final _deceptive = RegExp(
    // Control characters, text direction marks, blank letters and tags. A
    // carriage return at the end is only a Windows line break.
    r'(?!\r$)[\x00-\x08\x0A-\x1F\x7F-\x9F\u00AD\u034F\u061C\u115F\u1160'
    r'\u17B4\u17B5\u180B-\u180F\u200B\u200E\u200F\u2028-\u202E\u2060-\u206F'
    r'\u3164\uFEFF\uFFA0\u{E0000}-\u{E0FFF}]'
    // Joiners and variation selectors belong in emoji and in some scripts, but
    // not after Latin text, except in keycap emoji such as 1\uFE0F\u20E3.
    r'|(?<=^|[\x00-\x7F\u00C0-\u024F])[\u200C\u200D\uFE00-\uFE0F](?!\u20E3)'
    r'|(?<=[\u200C\u200D\uFE00-\uFE0F])[\uFE00-\uFE0F]',
    unicode: true,
  );

  /// [text] as it is drawn. Tabs become spaces, because Flutter does not draw
  /// tabs at tab stops. Deceptive characters become a visible mark.
  late final String display = _toDisplayText();

  /// Where each source character starts in [display]. Null when they match.
  late final List<int>? _displayStarts = text.contains('\t')
      ? _computeDisplayStarts()
      : null;

  int toDisplay(int sourceOffset) =>
      _displayStarts?[sourceOffset] ?? sourceOffset;

  /// The source offset closest to [displayOffset].
  int toSource(int displayOffset) {
    final starts = _displayStarts;
    if (starts == null) return displayOffset;
    var best = 0;
    for (var i = 1; i < starts.length; i++) {
      if ((starts[i] - displayOffset).abs() <
          (starts[best] - displayOffset).abs()) {
        best = i;
      }
    }
    return best;
  }

  String _toDisplayText() {
    final visible = text.replaceAllMapped(
      _deceptive,
      // Keeps the length, so that offsets still match the source.
      (match) => '\uFFFD' * match[0]!.length,
    );
    if (!text.contains('\t')) return visible;
    final buffer = StringBuffer();
    for (final unit in visible.codeUnits) {
      if (unit == 0x09) {
        buffer.write(' ' * (_tabWidth - buffer.length % _tabWidth));
      } else {
        buffer.writeCharCode(unit);
      }
    }
    return buffer.toString();
  }

  List<int> _computeDisplayStarts() {
    final starts = <int>[];
    var column = 0;
    for (final unit in text.codeUnits) {
      starts.add(column);
      column += unit == 0x09 ? _tabWidth - column % _tabWidth : 1;
    }
    return starts..add(column);
  }
}
