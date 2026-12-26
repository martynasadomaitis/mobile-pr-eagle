import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import 'code_document.dart';

/// A place between two characters of the source text.
@immutable
class CodePosition implements Comparable<CodePosition> {
  const CodePosition(this.line, this.offset);

  /// Index into the list of lines, not the line number shown to the user.
  final int line;
  final int offset;

  @override
  int compareTo(CodePosition other) =>
      line != other.line ? line - other.line : offset - other.offset;

  @override
  bool operator ==(Object other) =>
      other is CodePosition && other.line == line && other.offset == offset;

  @override
  int get hashCode => Object.hash(line, offset);

  @override
  String toString() => '$line:$offset';
}

/// The selected text, kept as positions in the source rather than in widgets.
///
/// Lines that have scrolled away stay selected and copy correctly.
class CodeSelectionController extends ChangeNotifier {
  CodeSelectionController(this._columns);

  /// One list of lines, or the old and the new lines side by side. A line is
  /// null where the other side has a line without a counterpart.
  List<List<CodeLine?>> _columns;

  /// The side that the selection is on.
  int get column => _column;
  int _column = 0;

  String _textOf(int line) => _columns[_column][line]?.text ?? '';

  /// The two ends of the selection. Either one can come first, so a handle can
  /// be dragged past the other.
  CodePosition? _a;
  CodePosition? _b;

  CodePosition? get a => _a;
  CodePosition? get b => _b;

  bool get isEmpty => _a == null || _a == _b;

  CodePosition get start => _a!.compareTo(_b!) <= 0 ? _a! : _b!;
  CodePosition get end => _a!.compareTo(_b!) <= 0 ? _b! : _a!;

  /// Replaces the lines and returns whether their text is the same. Colours
  /// arrive after the text, and must not clear a selection. The caller
  /// rebuilds, so listeners are not notified.
  bool replaceLines(List<List<CodeLine?>> columns) {
    final sameText = _haveSameText(_columns, columns);
    _columns = columns;
    if (!sameText) _a = _b = null;
    return sameText;
  }

  static bool _haveSameText(List<List<CodeLine?>> a, List<List<CodeLine?>> b) {
    if (a.length != b.length) return false;
    for (var column = 0; column < a.length; column++) {
      if (a[column].length != b[column].length) return false;
      for (var row = 0; row < a[column].length; row++) {
        if (a[column][row]?.text != b[column][row]?.text) return false;
      }
    }
    return true;
  }

  void select(CodePosition a, CodePosition b, {int? column}) {
    if (a == _a && b == _b && (column ?? _column) == _column) return;
    _column = column ?? _column;
    _a = a;
    _b = b;
    notifyListeners();
  }

  void clear() {
    if (_a == null) return;
    _a = _b = null;
    notifyListeners();
  }

  static final _word = RegExp(
    r'[\p{L}\p{N}_$]+|\s+|[^\p{L}\p{N}_$\s]+',
    unicode: true,
  );

  /// The word, run of spaces or run of symbols at [position].
  (CodePosition, CodePosition) wordAt(CodePosition position, {int? column}) {
    final line = _columns[column ?? _column][position.line]?.text ?? '';
    // The rest of a Windows line break cannot be seen, so it is no word.
    final text = line.endsWith('\r')
        ? line.substring(0, line.length - 1)
        : line;
    if (text.isEmpty) return (position, position);
    final offset = math.min(position.offset, text.length);
    // Looks only as far as needed, because a line can be very long.
    for (var reach = 100; ; reach *= 4) {
      final from = math.max(0, offset - reach);
      final to = math.min(text.length, offset + reach);
      final match = _word
          .allMatches(text.substring(from, to))
          .firstWhere((m) => offset < from + m.end || from + m.end == to);
      final start = from + match.start, end = from + match.end;
      // One more character, because an emoji may be cut in half there.
      if ((from == 0 || start > from + 1) &&
          (to == text.length || end < to - 1)) {
        return (
          CodePosition(position.line, start),
          CodePosition(position.line, end),
        );
      }
    }
  }

  /// The selected part of a line, or null when the line is not selected.
  /// `continues` is true when the line break after it is selected as well.
  ({int start, int end, bool continues})? rangeIn(int line) {
    if (isEmpty) return null;
    final start = this.start, end = this.end;
    if (line < start.line || line > end.line) return null;
    return (
      start: line == start.line ? start.offset : 0,
      end: line == end.line ? end.offset : _textOf(line).length,
      continues: line < end.line,
    );
  }

  String get text {
    if (isEmpty) return '';
    return [
      for (var i = start.line; i <= end.line; i++)
        if (_columns[_column][i]?.text case final text?)
          if (rangeIn(i) case (:final start, :final end, continues: _))
            text.substring(start, end),
    ].join('\n');
  }
}
