import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../../core/conflicts.dart';
import '../../core/diff.dart';

export '../../core/diff.dart' show LineKind, TextPart;

/// A part of a line with its own colour. Offsets count characters of the source
/// text.
class CodeSpan {
  const CodeSpan(this.start, this.end, this.scope);

  final int start;
  final int end;

  /// What it is to highlight.js, such as `title.function`.
  final String scope;
}

/// One line of code as it appears in the viewer.
class CodeLine {
  CodeLine(
    this.text, {
    this.number,
    this.kind = LineKind.context,
    this.spans = const [],
    this.removedAbove = false,
    this.removedBelow = false,
    this.findNewParts,
    this.conflict,
  });

  static const _tabWidth = 4;

  /// The source text, without a line break. This is what gets copied.
  final String text;
  final int? number;
  final LineKind kind;
  final List<CodeSpan> spans;

  /// Whether lines that are not shown were removed next to this one.
  final bool removedAbove;
  final bool removedBelow;

  /// The merge conflict that this line is part of, if any.
  final Conflict? conflict;

  /// Finds [newParts]. It takes some time, so only lines on screen need it.
  final List<TextPart> Function()? findNewParts;

  /// What is new inside this line, if it replaced a similar one.
  late final List<TextPart> newParts = findNewParts?.call() ?? const [];

  bool get isChanged =>
      kind != LineKind.context || removedAbove || removedBelow;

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

  /// The source character that is drawn at [displayOffset].
  int characterAt(int displayOffset) {
    final starts = _displayStarts;
    if (starts == null) return displayOffset;
    return math.max(0, starts.lastIndexWhere((s) => s <= displayOffset));
  }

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

  /// Columns that a character takes. Outside Latin scripts it can be two.
  static int _columnsOf(int codeUnit) => codeUnit > 0x1100 ? 2 : 1;

  /// How many columns [display] takes at most.
  late final int columns = display.codeUnits.fold(
    0,
    (sum, unit) => sum + _columnsOf(unit),
  );

  List<int> _parts = const [0];
  int? _partsWidth;

  /// Where the parts start when [display] is cut into parts of at most [width]
  /// columns, or of any length when that is null.
  List<int> partsFor(int? width) {
    if (width == null || columns <= width) return const [0];
    if (width != _partsWidth) {
      _parts = _cut(width);
      _partsWidth = width;
    }
    return _parts;
  }

  /// Whether every character is a single code unit, without accents to combine.
  late final bool _isSimple = display.codeUnits.every((unit) => unit < 0x300);

  List<int> _cut(int width) {
    final parts = [0];
    var used = 0, at = 0;
    // The last place after a space, and the columns used up to there.
    int? space;
    var usedAtSpace = 0;
    var hasText = false;
    void add(int length, int size, {required bool isSpace}) {
      if (used + size > width && at > parts.last) {
        // Cutting at a space close to the start would waste most of the row.
        if (space case final space? when usedAtSpace * 3 > width) {
          parts.add(space);
          used -= usedAtSpace;
        } else {
          parts.add(at);
          used = 0;
        }
        space = null;
      }
      used += size;
      at += length;
      if (!isSpace) {
        hasText = true;
      } else if (hasText) {
        space = at;
        usedAtSpace = used;
      }
    }

    if (_isSimple) {
      // Much faster, which matters while pinching a file of one long line.
      for (final unit in display.codeUnits) {
        add(1, 1, isSpace: unit == 0x20);
      }
      return parts;
    }
    // Never cuts through an emoji or an accented letter.
    for (final character in display.characters) {
      add(
        character.length,
        character.codeUnits.fold(0, (sum, unit) => sum + _columnsOf(unit)),
        isSpace: character == ' ',
      );
    }
    return parts;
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
