import 'dart:math' as math;
import 'dart:typed_data';

import 'code_document.dart';

/// Lines of text inside a row, from [first] up to [end].
typedef RowPiece = ({int row, int first, int end});

/// How tall every row is, counted in lines of text. Long lines can be cut into
/// parts below each other. The heights follow from the text alone, so a row's
/// position is known without laying out the ones above it.
///
/// A very tall row is made of several pieces, so that only what is on screen
/// has to be drawn.
class CodeRows {
  CodeRows(this.columns, this.partWidth)
    : _ends = partWidth == null ? null : Uint32List(columns.first.length),
      _pieceEnds = partWidth == null ? null : Uint32List(columns.first.length) {
    final ends = _ends, pieceEnds = _pieceEnds;
    if (ends == null || pieceEnds == null) return;
    var end = 0, pieceEnd = 0;
    for (var row = 0; row < ends.length; row++) {
      var most = 1;
      for (final lines in columns) {
        final parts = lines[row]?.partsFor(partWidth).length ?? 1;
        if (parts > most) most = parts;
      }
      ends[row] = end += most;
      pieceEnds[row] = pieceEnd += (most / pieceHeight).ceil();
    }
  }

  /// How many lines of text a piece has at most.
  static const pieceHeight = 40;

  /// One list of lines, or two of the same length to show side by side.
  final List<List<CodeLine?>> columns;

  /// The longest part of a line in characters, or null to keep lines whole.
  final int? partWidth;

  /// Lines of text up to the end of each row, or null when every row has one.
  final Uint32List? _ends;

  /// Pieces up to the end of each row, or null when every row has one.
  final Uint32List? _pieceEnds;

  int get length => columns.first.length;

  /// The height of the rows before [row], which can be [length].
  int top(int row) => _before(_ends, row);

  int height(int row) => top(row + 1) - top(row);

  /// The row at a height from the top. Can be out of range.
  int rowAt(double y) {
    final ends = _ends;
    return ends == null || y < 0 ? y.floor() : _find(ends, y);
  }

  /// How many pieces come before [row], which can be [length].
  int piecesBefore(int row) => _before(_pieceEnds, row);

  /// The piece with this number, counted from the start of the file.
  RowPiece piece(int number) {
    final ends = _pieceEnds;
    if (ends == null) return (row: number, first: 0, end: 1);
    final row = _find(ends, number);
    final first = (number - piecesBefore(row)) * pieceHeight;
    return (
      row: row,
      first: first,
      end: math.min(first + pieceHeight, height(row)),
    );
  }

  /// The number of the piece at a height from the top. Can be out of range.
  int pieceAt(double y) {
    final row = rowAt(y);
    if (row < 0 || row >= length) return row < 0 ? row : piecesBefore(length);
    return piecesBefore(row) + (y - top(row)) ~/ pieceHeight;
  }

  List<int> partsOf(CodeLine line) => line.partsFor(partWidth);

  static int _before(Uint32List? ends, int row) =>
      ends == null || row == 0 ? row : ends[row - 1];

  /// The first row that ends after [value].
  static int _find(Uint32List ends, num value) {
    var low = 0, high = ends.length;
    while (low < high) {
      final middle = (low + high) >> 1;
      if (ends[middle] <= value) {
        low = middle + 1;
      } else {
        high = middle;
      }
    }
    return low;
  }
}
