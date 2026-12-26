import 'package:flutter_test/flutter_test.dart';
import 'package:pr_eagle/core/diff.dart';
import 'package:pr_eagle/core/models.dart';
import 'package:pr_eagle/features/code_viewer/code_colors.dart';
import 'package:pr_eagle/features/code_viewer/code_document.dart';
import 'package:pr_eagle/features/code_viewer/file_page.dart';

void main() {
  /// A 100-line file. Lines 10 and 11 became one, and line 50 was added after
  /// what was line 50.
  final content = [
    for (var i = 1; i <= 100; i++) i == 10 || i == 50 ? 'new $i' : 'line $i',
  ];
  final diff = FileDiff.parse('''
@@ -9,4 +9,3 @@
 line 9
-old 10
-old 11
+new 10
 line 11
@@ -50,2 +49,3 @@
 line 49
+new 50
 line 51
''');

  String show(CodeLine? line) => line == null
      ? '~'
      : '${line.number}${switch (line.kind) {
          LineKind.context => ' ',
          LineKind.added => '+',
          LineKind.removed => '-',
        }}${line.text}';

  test('unified shows removed lines above added ones, and what is between', () {
    final page = unifiedPage(diff, content: content);
    expect(page.lines.map(show), [
      '9 line 9',
      '10-old 10',
      '11-old 11',
      '10+new 10',
      '11 line 11',
      '49 line 49',
      '50+new 50',
      '51 line 51',
    ]);
    expect(
      page.gaps.map((row, gap) => MapEntry(row, (gap.count, gap.hidden))),
      {-1: (8, 8), 4: (37, 37), 7: (49, 49)},
    );
    expect(page.gaps[-1]!.isFirst, isTrue);
    expect(page.gaps[7]!.isLast, isTrue);
  });

  test('without the content, the end of the file is not known', () {
    final page = unifiedPage(diff, shown: {1: (top: 20, bottom: 0)});
    expect(page.lines, hasLength(8));
    expect(page.gaps.keys, [-1, 4]);
  });

  test('unchanged lines open from both ends, and close again', () {
    var page = unifiedPage(
      diff,
      content: content,
      shown: {1: (top: 2, bottom: 1)},
    );
    expect(page.lines.map(show).skip(4).take(5), [
      '11 line 11',
      '12 line 12',
      '13 line 13',
      '48 line 48',
      '49 line 49',
    ]);
    expect(page.gaps[6]!.hidden, 34);

    // More than there is, as after opening everything.
    page = unifiedPage(
      diff,
      content: content,
      shown: {0: (top: 0, bottom: 999), 1: (top: 30, bottom: 30)},
    );
    expect(show(page.lines.first), '1 line 1');
    expect(page.lines, hasLength(8 + 8 + 37));
    expect(page.gaps.map((row, gap) => MapEntry(row, gap.hidden)), {
      7: 0,
      49: 0,
      52: 49,
    });
  });

  test('showing all lines leaves nothing to open', () {
    var page = unifiedPage(diff, content: content, showsAll: true);
    expect(page.lines, hasLength(100 + 2));
    expect(page.gaps, isEmpty);
    page = sideBySidePage(diff, content: content, showsAll: true);
    expect(page.lines.nonNulls.map((line) => line.text), content);
    expect(page.oldLines!.nonNulls, hasLength(100));
    expect(page.gaps, isEmpty);
    // Before the content has loaded, they are still missing.
    expect(unifiedPage(diff, showsAll: true).gaps, hasLength(2));
  });

  test('side by side pairs old and new lines', () {
    final page = sideBySidePage(
      diff,
      content: content,
      shown: {1: (top: 1, bottom: 0)},
    );
    expect(page.oldLines!.map(show), [
      '9 line 9',
      '10-old 10',
      '11-old 11',
      '12 line 11',
      '13 line 12',
      '50 line 49',
      '~',
      '51 line 51',
    ]);
    expect(page.lines.map(show), [
      '9 line 9',
      '10+new 10',
      '~',
      '11 line 11',
      '12 line 12',
      '49 line 49',
      '50+new 50',
      '51 line 51',
    ]);
    expect(page.gaps.keys, [-1, 4, 7]);
  });

  test('both diffs tell what is new inside a line, whatever is beside it', () {
    final diff = FileDiff.parse('@@ -1,2 +1,3 @@\n-a = 1;\n b\n+c\n+a = 2;\n');
    expect(diff.newPartsOf(diff.blocks.single.lines.last), isEmpty);

    final change = FileDiff.parse(
      '@@ -1 +1,2 @@\n-\uFEFFretries = 1;\n+\uFEFFa comment\n+retries = 2;\n',
    );
    for (final page in [unifiedPage(change), sideBySidePage(change)]) {
      expect(page.lines.last!.newParts, [(start: 10, end: 11)]);
      expect(page.lines[page.lines.length - 2]!.newParts, isEmpty);
    }
    expect(unifiedPage(change).lines.first!.newParts, isEmpty);
  });

  test('the full file marks added lines and where lines were removed', () {
    final page = fullPage(diff, content);
    expect(page.lines, hasLength(100));
    expect(
      [
        for (final line in page.lines)
          if (line!.kind == LineKind.added) line.number,
      ],
      [10, 50],
    );
    expect(
      [
        for (final line in page.lines)
          if (line!.removedAbove || line.removedBelow) line.number,
      ],
      [10],
    );
    final end = fullPage(FileDiff.parse('@@ -2,2 +2 @@\n b\n-c\n'), ['a', 'b']);
    expect(end.lines.last!.removedBelow, isTrue);
    expect(end.lines.last!.removedAbove, isFalse);
  });

  test('colours belong to the changed file', () {
    final tokens = [
      for (var i = 1; i <= 100; i++) [(start: 0, end: i % 5, scope: 'string')],
    ];
    final color = CodeColors.forScope('string');
    final page = sideBySidePage(diff, content: content, tokens: tokens);
    expect(page.lines[1]!.spans.single.color, color);
    expect(page.oldLines![1]!.spans, isEmpty);
    // Unchanged lines have the same text on both sides.
    expect(page.oldLines![4]!.spans.single.end, 49 % 5);
  });

  test('colours fit a line with a byte order mark', () {
    final diff = FileDiff.parse('@@ -1 +1 @@\n-a\n+\uFEFFlet a\n');
    final page = unifiedPage(
      diff,
      tokens: [
        [(start: 0, end: 3, scope: 'keyword')],
      ],
    );
    final span = page.lines.last!.spans.single;
    expect(page.lines.last!.text.substring(span.start, span.end), 'let');
  });

  test('notes where a file ends without a line break', () {
    final diff = FileDiff.parse(
      '@@ -1 +1,2 @@\n-a\n\\ No newline at end of file\n+a\n+b\n',
    );
    expect(unifiedPage(diff).unfinished, {
      0: {FileSide.old},
    });
    expect(sideBySidePage(diff).unfinished, {
      0: {FileSide.old},
    });
    final both = FileDiff.parse(
      '@@ -1 +1 @@\n-a\n\\ No newline at end of file\n'
      '+b\n\\ No newline at end of file\n',
    );
    expect(unifiedPage(both).unfinished, {
      0: {FileSide.old},
      1: {FileSide.now},
    });
    expect(sideBySidePage(both).unfinished, {
      0: {FileSide.old, FileSide.now},
    });
  });
}
