import '../../core/diff.dart';
import '../../core/models.dart';
import '../comments/comment_threads.dart';
import 'code_document.dart';
import 'file_page.dart';

/// Finds the rows of a page that show lines of a file.
class LineRows {
  LineRows(FilePage page, this._diff) {
    for (final lines in [?page.oldLines, page.lines]) {
      for (final (row, line) in lines.indexed) {
        if (line case CodeLine(kind: LineKind.removed, :final number?)) {
          _removed[number] = row;
        }
      }
    }
    for (final (row, line) in page.lines.indexed) {
      if (line case CodeLine(
        :final kind,
        :final number?,
      ) when kind != LineKind.removed) {
        _now[number] = row;
      }
    }
  }

  final FileDiff _diff;

  /// Rows by the number of the removed line, and of the line in the new file.
  final _removed = <int, int>{};
  final _now = <int, int>{};

  /// The row to put something after that is about a line. When the line is not
  /// shown, that is the last row before it, or -1.
  ({int row, bool isShown}) after(FileSide side, int number) {
    if (side == FileSide.old) {
      if (_removed[number] case final row?) return (row: row, isShown: true);
      number = _diff.newNumberAt(number);
    }
    final row = _now[number];
    if (row != null) return (row: row, isShown: side == FileSide.now);
    for (var before = number - 1; before > 0; before--) {
      if (_now[before] case final row?) return (row: row, isShown: false);
    }
    return (row: -1, isShown: false);
  }

  /// The first and the last row of some lines, or null when they do not show.
  (int, int)? of(FileLines lines) {
    final last = after(lines.side, lines.last);
    if (!last.isShown) return null;
    final first = after(lines.side, lines.first);
    // Lines before a side by side row can be further down.
    return first.isShown && first.row < last.row
        ? (first.row, last.row)
        : (last.row, last.row);
  }
}

/// A thread to show below a row.
typedef PlacedThread = ({CommentThread thread, bool isAtLine});

/// Sorts threads by the row that they follow, which is -1 above the first one.
/// Outdated comments have no place, so they are left out.
Map<int, List<PlacedThread>> placeThreads(
  Iterable<CommentThread> threads,
  LineRows rows,
) {
  final placed = <int, List<PlacedThread>>{};
  for (final thread in threads) {
    if (thread.isOutdated) continue;
    final lines = thread.place?.lines;
    final (:row, :isShown) = lines == null
        ? (row: -1, isShown: false)
        : rows.after(lines.side, lines.last);
    (placed[row] ??= []).add((thread: thread, isAtLine: isShown));
  }
  return placed;
}

/// What to comment on after choosing rows of a page. The last row decides
/// between the old and the new file, when there are lines of both.
FileLines? linesOfRows(FilePage page, int column, int first, int last) {
  final lines = column == 0 && page.oldLines != null
      ? page.oldLines!
      : page.lines;
  FileLines? found;
  for (var row = last; row >= first; row--) {
    final line = lines[row];
    if (line == null) continue;
    // Beside each other, an unchanged line has its old number on the left.
    final isOld = line.kind == LineKind.removed;
    final number = isOld ? line.number : page.lines[row]?.number;
    if (number == null) continue;
    final side = isOld ? FileSide.old : FileSide.now;
    if (found == null) {
      found = (side: side, first: number, last: number);
    } else if (found.side == side) {
      found = (side: side, first: number, last: found.last);
    }
  }
  return found;
}
