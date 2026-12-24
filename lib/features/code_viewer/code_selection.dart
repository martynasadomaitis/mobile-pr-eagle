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
  CodeSelectionController(this._lines);

  List<CodeLine> _lines;

  /// The two ends of the selection. Either one can come first, so a handle can
  /// be dragged past the other.
  CodePosition? _a;
  CodePosition? _b;

  CodePosition? get a => _a;
  CodePosition? get b => _b;

  bool get isEmpty => _a == null || _a == _b;

  CodePosition get start => _a!.compareTo(_b!) <= 0 ? _a! : _b!;
  CodePosition get end => _a!.compareTo(_b!) <= 0 ? _b! : _a!;

  set lines(List<CodeLine> value) {
    if (identical(value, _lines)) return;
    // Colours arrive after the text, and must not clear a selection.
    final sameText =
        value.length == _lines.length &&
        Iterable<int>.generate(
          value.length,
        ).every((i) => value[i].text == _lines[i].text);
    _lines = value;
    // The caller rebuilds, so listeners are not notified here.
    if (!sameText) _a = _b = null;
  }

  void select(CodePosition a, CodePosition b) {
    if (a == _a && b == _b) return;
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
  (CodePosition, CodePosition) wordAt(CodePosition position) {
    final text = _lines[position.line].text;
    for (final match in _word.allMatches(text)) {
      if (position.offset < match.end || match.end == text.length) {
        return (
          CodePosition(position.line, match.start),
          CodePosition(position.line, match.end),
        );
      }
    }
    return (position, position);
  }

  /// The selected part of a line, or null when the line is not selected.
  /// `continues` is true when the line break after it is selected as well.
  ({int start, int end, bool continues})? rangeIn(int line) {
    if (isEmpty) return null;
    final start = this.start, end = this.end;
    if (line < start.line || line > end.line) return null;
    return (
      start: line == start.line ? start.offset : 0,
      end: line == end.line ? end.offset : _lines[line].text.length,
      continues: line < end.line,
    );
  }

  String get text {
    if (isEmpty) return '';
    final buffer = StringBuffer();
    for (var i = start.line; i <= end.line; i++) {
      final range = rangeIn(i)!;
      buffer.write(_lines[i].text.substring(range.start, range.end));
      if (range.continues) buffer.write('\n');
    }
    return buffer.toString();
  }
}
