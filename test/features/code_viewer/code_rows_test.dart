import 'package:flutter_test/flutter_test.dart';
import 'package:pr_eagle/features/code_viewer/code_document.dart';
import 'package:pr_eagle/features/code_viewer/code_rows.dart';

void main() {
  test('a very tall row is made of pieces', () {
    final rows = CodeRows([
      [CodeLine('short'), CodeLine('x' * 1000), CodeLine('y' * 25), null],
    ], 10);
    expect(
      [for (var row = 0; row < 4; row++) rows.height(row)],
      [1, 100, 3, 1],
    );
    expect(rows.piecesBefore(4), 6);
    expect(
      [for (var i = 0; i < 6; i++) rows.piece(i)],
      [
        (row: 0, first: 0, end: 1),
        (row: 1, first: 0, end: 40),
        (row: 1, first: 40, end: 80),
        (row: 1, first: 80, end: 100),
        (row: 2, first: 0, end: 3),
        (row: 3, first: 0, end: 1),
      ],
    );
    expect(
      [
        for (final y in [-0.5, 0.9, 1.0, 40.9, 41.0, 100.9, 101.0, 105.0])
          rows.pieceAt(y),
      ],
      [-1, 0, 1, 1, 2, 3, 4, 6],
    );
  });

  test('without wrapping, every row is one piece', () {
    final rows = CodeRows([
      [CodeLine('x' * 1000), CodeLine('')],
    ], null);
    expect(rows.top(2), 2);
    expect(rows.piece(1), (row: 1, first: 0, end: 1));
    expect(rows.pieceAt(1.5), 1);
  });

  test('plain text is cut like text with other characters', () {
    // The accent at the end makes it take the slower way.
    const text = '  some words, a_very_long_name_without_spaces and the rest';
    final plain = CodeLine(text).partsFor(12);
    expect(CodeLine('$text e\u0301').partsFor(12).take(plain.length), plain);
    expect(plain.length, greaterThan(4));
  });
}
