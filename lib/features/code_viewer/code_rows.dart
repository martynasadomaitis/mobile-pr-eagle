import 'dart:typed_data';

import 'code_document.dart';

/// How tall every row is, counted in lines of text. Long lines can be cut into
/// parts below each other. The heights follow from the text alone, so a row's
/// position is known without laying out the ones above it.
class CodeRows {
  CodeRows(this.columns, this.partWidth)
    : _ends = partWidth == null ? null : Uint32List(columns.first.length) {
    final ends = _ends;
    if (ends == null) return;
    var end = 0;
    for (var row = 0; row < ends.length; row++) {
      var most = 1;
      for (final lines in columns) {
        final parts = lines[row]?.partsFor(partWidth).length ?? 1;
        if (parts > most) most = parts;
      }
      ends[row] = end += most;
    }
  }

  /// One list of lines, or two of the same length to show side by side.
  final List<List<CodeLine?>> columns;

  /// The longest part of a line in characters, or null to keep lines whole.
  final int? partWidth;

  /// Lines of text up to the end of each row, or null when every row has one.
  final Uint32List? _ends;

  int get length => columns.first.length;

  /// The height of the rows before [row], which can be [length].
  int top(int row) {
    final ends = _ends;
    return ends == null || row == 0 ? row : ends[row - 1];
  }

  int height(int row) => top(row + 1) - top(row);

  /// The row at a height from the top. Can be out of range.
  int rowAt(double y) {
    final ends = _ends;
    if (ends == null || y < 0) return y.floor();
    var low = 0, high = ends.length;
    while (low < high) {
      final middle = (low + high) >> 1;
      if (ends[middle] <= y) {
        low = middle + 1;
      } else {
        high = middle;
      }
    }
    return low;
  }

  List<int> partsOf(CodeLine line) => line.partsFor(partWidth);
}
