import 'package:flutter_test/flutter_test.dart';
import 'package:pr_eagle/core/diff.dart';
import 'package:pr_eagle/core/models.dart';
import 'package:pr_eagle/features/code_viewer/file_page.dart';
import 'package:pr_eagle/features/code_viewer/thread_places.dart';

/// A 30-line file. Lines 5 and 6 became one, and line 20 was added.
const _source = '''
@@ -4,4 +4,3 @@
 l4
-old5
-old6
+new5
 l7
@@ -20,1 +19,2 @@
 l20
+new20
''';

const _old = FileSide.old, _now = FileSide.now;

void main() {
  final diff = FileDiff.parse(_source);
  final content = [
    for (var i = 1; i <= 30; i++)
      if (i == 5) 'new5' else if (i != 6) 'l$i',
  ]..insert(19, 'new20');

  test('knows where old lines went', () {
    expect(diff.leadsTo(content), isTrue);
    expect(
      [
        for (final number in [1, 4, 5, 6, 7, 10, 20, 21])
          diff.newNumberAt(number),
      ],
      [1, 4, 4, 4, 6, 9, 19, 21],
    );
  });

  test('finds the rows of lines, or the one before a hidden line', () {
    // 0 l4, 1 -old5, 2 -old6, 3 +new5, 4 l7, 5 l20, 6 +new20
    final unified = LineRows(unifiedPage(diff, content: content), diff);
    expect(unified.after(_old, 6), (row: 2, isShown: true));
    expect(unified.after(_now, 5), (row: 3, isShown: true));
    expect(unified.after(_now, 12), (row: 4, isShown: false));
    expect(unified.after(_now, 2), (row: -1, isShown: false));
    expect(unified.after(_now, 28), (row: 6, isShown: false));
    // An unchanged line by its old number.
    expect(unified.after(_old, 20).row, 5);
    expect(unified.of((side: _old, first: 5, last: 6)), (1, 2));
    expect(unified.of((side: _now, first: 1, last: 5)), (3, 3));
    expect(unified.of((side: _now, first: 12, last: 13)), isNull);

    // The removed lines are not there.
    final full = LineRows(fullPage(diff, content), diff);
    expect(full.after(_old, 5), (row: 3, isShown: false));

    // 0 l4 | l4, 1 old5 | new5, 2 old6 |, 3 l7 | l7
    final split = LineRows(sideBySidePage(diff, content: content), diff);
    expect(split.after(_old, 6), (row: 2, isShown: true));
    expect(split.after(_now, 5), (row: 1, isShown: true));
  });

  test('comments on the lines of the chosen rows', () {
    final unified = unifiedPage(diff, content: content);
    expect(linesOfRows(unified, 0, 1, 2), (side: _old, first: 5, last: 6));
    // The last row decides.
    expect(linesOfRows(unified, 0, 0, 3), (side: _now, first: 4, last: 5));

    final split = sideBySidePage(diff, content: content);
    expect(linesOfRows(split, 0, 1, 2), (side: _old, first: 5, last: 6));
    expect(linesOfRows(split, 1, 1, 2), (side: _now, first: 5, last: 5));
    // An unchanged line has two numbers, and counts as a new one.
    expect(linesOfRows(split, 0, 3, 3), (side: _now, first: 6, last: 6));
    expect(linesOfRows(split, 1, 2, 2), isNull);
  });
}
