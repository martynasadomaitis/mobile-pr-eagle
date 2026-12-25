import 'package:flutter_test/flutter_test.dart';
import 'package:pr_eagle/core/diff.dart';

void main() {
  String show(DiffLine line) =>
      '${line.oldNumber ?? ''}|${line.newNumber ?? ''}|'
      '${switch (line.kind) {
        LineKind.context => ' ',
        LineKind.added => '+',
        LineKind.removed => '-',
      }}${line.text}${line.endsFile ? '⏏' : ''}';

  test('reads blocks with the numbers of both files', () {
    final diff = FileDiff.parse('''
diff --git a/a.ts b/a.ts
index 1..2 100644
--- a/a.ts
+++ b/a.ts
@@ -2,3 +2,4 @@ function a() {
 b
-c
+C
+D
 e
@@ -20 +21 @@
-x
+y
''');
    expect(diff.blocks, hasLength(2));
    expect(diff.blocks.first.lines.map(show), [
      '2|2| b',
      '3||-c',
      '|3|+C',
      '|4|+D',
      '4|5| e',
    ]);
    expect(diff.blocks.last.oldStart, 20);
    expect(diff.blocks.last.newStart, 21);
    expect(diff.blocks.last.lines.map(show), ['20||-x', '|21|+y']);
  });

  test('is not confused by changed lines that look like headers', () {
    final diff = FileDiff.parse('''
--- a/a.sql
+++ b/a.sql
@@ -1,3 +1,3 @@
--- old comment
-@@ -1 +1 @@
+++ counter
+diff --git
 last
''');
    expect(diff.blocks.single.lines.map((line) => line.text), [
      '-- old comment',
      '@@ -1 +1 @@',
      '++ counter',
      'diff --git',
      'last',
    ]);
  });

  test('knows new, deleted, emptied, renamed and binary files', () {
    final added = FileDiff.parse('@@ -0,0 +1,2 @@\n+a\n+b\n').blocks.single;
    expect((added.oldStart, added.newStart), (1, 1));
    expect(added.lines.map(show), ['|1|+a', '|2|+b']);
    final deleted = FileDiff.parse('@@ -1,2 +0,0 @@\n-a\n-b\n').blocks.single;
    expect((deleted.oldStart, deleted.newStart), (1, 1));
    // Removed from the middle, without unchanged lines around.
    final middle = FileDiff.parse('@@ -5,2 +4,0 @@\n-a\n-b\n').blocks.single;
    expect((middle.oldStart, middle.newStart), (5, 5));
    for (final empty in [
      '',
      'diff --git a/a b/b\nsimilarity index 100%\nrename from a\nrename to b\n',
      'diff --git a/a b/a\nBinary files a/a and b/a differ\n',
    ]) {
      final diff = FileDiff.parse(empty);
      expect(diff.blocks, isEmpty);
      expect(diff.isBinary, empty.contains('Binary'));
    }
    expect(FileDiff.parse('GIT binary patch\nliteral 3\n').isBinary, isTrue);
    expect(FileDiff.parse('@@ -1 +1 @@\n-GIT\n+x\n').isBinary, isFalse);
  });

  test('keeps Windows line breaks, and notes a missing last one', () {
    final diff = FileDiff.parse(
      '@@ -1,2 +1,2 @@\n a\r\n-b\r\n\\ No newline at end of file\n+c\r\n'
      '\\ No newline at end of file\n',
    );
    expect(diff.blocks.single.lines.map(show), [
      '1|1| a\r',
      '2||-b\r⏏',
      '|2|+c\r⏏',
    ]);
  });

  test('stops at the next file', () {
    final diff = FileDiff.parse(
      'diff --git a/a b/a\n@@ -1 +1 @@\n-a\n+b\n'
      'diff --git a/c b/c\n@@ -1 +1 @@\n-c\n+d\n',
    );
    expect(diff.blocks, hasLength(1));
  });

  test('refuses what it cannot read', () {
    for (final bad in [
      '@@ what @@\n',
      '@@ -1,3 +1,3 @@\n a\n',
      // Only one line is missing.
      '@@ -1,2 +1,2 @@\n a\n',
      '@@ -1,2 +1,2 @@\n a\nwhat\n',
      '@@ -1,1 +1,1 @@\n\\ No newline at end of file\n',
    ]) {
      expect(() => FileDiff.parse(bad), throwsFormatException, reason: bad);
    }
  });

  test('tells whether a file is the result of the diff', () {
    final diff = FileDiff.parse('@@ -2 +2,2 @@\n-b\n+B\n+C\n');
    expect(diff.leadsTo(['a', 'B', 'C', 'd']), isTrue);
    expect(diff.leadsTo(['a', 'B']), isFalse);
    expect(diff.leadsTo(['a', 'b', 'C']), isFalse);
  });

  test('leaves out the byte order mark of a file', () {
    expect(splitLines('\uFEFFa\nb\n'), ['a', 'b']);
    final diff = FileDiff.parse('@@ -1 +1 @@\n-a\n+\uFEFFb\n');
    expect(diff.leadsTo(splitLines('\uFEFFb\n')), isTrue);
    expect(diff.leadsTo(['c']), isFalse);
  });

  test('splits a file into lines', () {
    expect(splitLines(''), isEmpty);
    expect(splitLines('a\n\nb'), ['a', '', 'b']);
    expect(splitLines('a\n\n'), ['a', '']);
  });
}
