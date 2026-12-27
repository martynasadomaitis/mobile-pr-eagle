import 'package:flutter_test/flutter_test.dart';
import 'package:pr_eagle/core/conflicts.dart';
import 'package:pr_eagle/core/diff.dart';

void main() {
  const file = 10;

  /// A diff of a file with the lines 1 to 10. Each change replaces the lines
  /// from the first up to but without the second number.
  FileDiff diff(List<(int, int, List<String>)> changes) {
    final lines = <DiffLine>[];
    var now = 1, at = 1;
    void keepTo(int end) {
      for (; at < end; at++) {
        lines.add(
          DiffLine(LineKind.context, '$at', oldNumber: at, newNumber: now++),
        );
      }
    }

    for (final (start, end, added) in changes) {
      keepTo(start);
      for (; at < end; at++) {
        lines.add(DiffLine(LineKind.removed, '$at', oldNumber: at));
      }
      for (final text in added) {
        lines.add(DiffLine(LineKind.added, text, newNumber: now++));
      }
    }
    keepTo(file + 1);
    return FileDiff([DiffBlock(oldStart: 1, newStart: 1, lines: lines)]);
  }

  /// Each conflict as `old lines > new lines > lines of the other branch`.
  List<String> find(
    List<(int, int, List<String>)> ours,
    List<(int, int, List<String>)> theirs,
  ) => [
    for (final it in findConflicts(diff(ours), diff(theirs)).all)
      '${it.oldFirst}-${it.oldEnd} > ${it.newFirst}-${it.newEnd} > '
          '${it.others.join(' ')}',
  ];

  // The expected results are those of `git merge-file --diff3`.
  test('changes of the same or of touching lines are conflicts', () {
    expect(
      find(
        [
          (3, 4, ['a']),
        ],
        [
          (3, 4, ['b']),
        ],
      ),
      ['3-4 > 3-4 > b'],
    );
    expect(
      find(
        [
          (3, 4, ['a']),
        ],
        [
          (4, 5, ['b']),
        ],
      ),
      ['3-5 > 3-5 > 3 b'],
    );
    // With a line in between they are not.
    expect(
      find(
        [
          (3, 4, ['a']),
        ],
        [
          (5, 6, ['b']),
        ],
      ),
      isEmpty,
    );
    // One change of the other branch connects two of the pull request.
    expect(
      find(
        [
          (2, 3, ['a', 'a']),
          (5, 6, ['c']),
        ],
        [
          (2, 6, ['b']),
        ],
      ),
      ['2-6 > 2-7 > b'],
    );
  });

  test('the same change in both is not a conflict', () {
    expect(
      find(
        [
          (3, 4, ['a']),
        ],
        [
          (3, 4, ['a']),
        ],
      ),
      isEmpty,
    );
    // Nor are the same lines at the start and the end of different ones.
    expect(
      find(
        [
          (3, 4, ['x', 'a', 'y']),
        ],
        [
          (3, 4, ['x', 'b', 'c', 'y']),
        ],
      ),
      ['3-4 > 4-5 > b c'],
    );
  });

  test('lines that one branch removed can be in conflict', () {
    expect(
      find(
        [(3, 5, [])],
        [
          (3, 4, ['b']),
        ],
      ),
      ['3-5 > 3-3 > b 4'],
    );
    expect(
      find(
        [
          (3, 4, ['a']),
        ],
        [(3, 4, [])],
      ),
      ['3-4 > 3-4 > '],
    );
  });

  test('numbers count what was added before', () {
    final found = findConflicts(
      diff([
        (1, 1, ['new', 'new']),
        (8, 9, ['a']),
      ]),
      diff([
        (8, 9, ['b']),
      ]),
    );
    final conflict = found.all.single;
    expect((conflict.newFirst, conflict.newEnd), (10, 11));
    expect(found.at(newNumber: 10), conflict);
    expect(found.at(oldNumber: 8), conflict);
    // An unchanged line has both numbers.
    expect(found.at(oldNumber: 8, newNumber: 9), isNull);
  });

  test('a file that the other branch deleted has no places', () {
    final deleted = FileDiff.parse(
      'diff --git a/a b/a\ndeleted file mode 100644\n--- a/a\n+++ /dev/null\n'
      '@@ -1 +0,0 @@\n-1\n',
    );
    final found = findConflicts(
      diff([
        (1, 2, ['a']),
      ]),
      deleted,
    );
    expect((found.isDeletedThere, found.all.length), (true, 0));
    // A removed line that looks like the header does not count.
    final text = FileDiff.parse(
      '--- a/a\n+++ b/a\n@@ -0,0 +1 @@\n+++ /dev/null',
    );
    expect(text.deletesFile, isFalse);
  });
}
