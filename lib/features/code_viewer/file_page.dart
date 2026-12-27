import 'dart:math' as math;

import '../../core/conflicts.dart';
import '../../core/diff.dart';
import '../../core/highlight/highlighter.dart';
import '../../core/models.dart';
import 'code_document.dart';

/// How many lines at the start and at the end of a [Gap] are shown.
typedef Shown = ({int top, int bottom});

/// Unchanged lines between two blocks of a diff, or at an end of the file.
class Gap {
  const Gap({
    required this.index,
    required this.count,
    required this.hidden,
    required this.isFirst,
    required this.isLast,
  });

  /// Counts the gaps of a file from its start.
  final int index;
  final int count;

  /// How many of its lines are not shown now.
  final int hidden;

  /// Whether nothing comes before it, or after it.
  final bool isFirst;
  final bool isLast;
}

/// The lines of a file as one of the views shows them.
class FilePage {
  const FilePage(
    this.lines, {
    this.oldLines,
    this.gaps = const {},
    this.unfinished = const {},
  });

  final List<CodeLine?> lines;

  /// Shown to the left of [lines] in the side by side view.
  final List<CodeLine?>? oldLines;

  /// Keyed by the index of the row that a gap follows, or -1.
  final Map<int, Gap> gaps;

  /// Rows with a line that ends the old or the new file without a line break.
  final Map<int, Set<FileSide>> unfinished;
}

/// The whole changed file, with marks where lines were added or removed.
FilePage fullPage(
  FileDiff diff,
  List<String> content, {
  List<List<HighlightToken>>? tokens,
  FileConflicts? conflicts,
}) {
  final added = <int>{};
  // Numbers of the lines that removed lines came before.
  final removed = <int>{};
  for (final block in diff.blocks) {
    var next = block.newStart;
    for (final line in block.lines) {
      switch (line.kind) {
        case LineKind.context:
          next++;
        case LineKind.added:
          added.add(next++);
        case LineKind.removed:
          removed.add(next);
      }
    }
  }
  return FilePage([
    for (var number = 1; number <= content.length; number++)
      CodeLine(
        content[number - 1],
        number: number,
        kind: added.contains(number) ? LineKind.added : LineKind.context,
        spans: _spans(tokens, number),
        conflict: conflicts?.at(newNumber: number),
        removedAbove: removed.contains(number),
        removedBelow:
            number == content.length && removed.contains(content.length + 1),
      ),
  ]);
}

/// The changed parts of a file, with removed lines above the added ones.
///
/// Needs the [content] of the changed file for the lines between the blocks.
/// With [showsAll] they all show, and there is nothing to open or hide.
FilePage unifiedPage(
  FileDiff diff, {
  List<String>? content,
  List<List<HighlightToken>>? tokens,
  FileConflicts? conflicts,
  Map<int, Shown> shown = const {},
  bool showsAll = false,
}) {
  final lines = <CodeLine>[];
  final gaps = <int, Gap>{};
  final unfinished = <int, Set<FileSide>>{};
  for (final item in _items(diff, content, shown, showsAll: showsAll)) {
    switch (item) {
      case final Gap gap:
        gaps[lines.length - 1] = gap;
      case final DiffLine line:
        if (line.endsFile) {
          unfinished[lines.length] = {
            if (_isOld(line)) FileSide.old,
            if (_isNew(line)) FileSide.now,
          };
        }
        lines.add(_line(diff, line, tokens, conflicts));
    }
  }
  return FilePage(lines, gaps: gaps, unfinished: unfinished);
}

/// Like [unifiedPage], with old lines beside the new ones that replace them.
FilePage sideBySidePage(
  FileDiff diff, {
  List<String>? content,
  List<List<HighlightToken>>? tokens,
  FileConflicts? conflicts,
  Map<int, Shown> shown = const {},
  bool showsAll = false,
}) {
  final oldLines = <CodeLine?>[], newLines = <CodeLine?>[];
  final gaps = <int, Gap>{};
  final unfinished = <int, Set<FileSide>>{};
  final removed = <DiffLine>[], added = <DiffLine>[];

  void add(DiffLine? before, DiffLine? after) {
    final ends = {
      if (before?.endsFile ?? false) FileSide.old,
      if (after?.endsFile ?? false) FileSide.now,
    };
    if (ends.isNotEmpty) unfinished[newLines.length] = ends;
    oldLines.add(
      before == null
          ? null
          : _line(diff, before, tokens, conflicts, isOld: true),
    );
    newLines.add(after == null ? null : _line(diff, after, tokens, conflicts));
  }

  void addChanges() {
    for (var i = 0; i < math.max(removed.length, added.length); i++) {
      add(removed.elementAtOrNull(i), added.elementAtOrNull(i));
    }
    removed.clear();
    added.clear();
  }

  for (final item in _items(diff, content, shown, showsAll: showsAll)) {
    switch (item) {
      case final Gap gap:
        addChanges();
        gaps[newLines.length - 1] = gap;
      case DiffLine(kind: LineKind.context):
        addChanges();
        add(item, item);
      case DiffLine(kind: LineKind.removed):
        // These replace something else than the lines added so far.
        if (added.isNotEmpty) addChanges();
        removed.add(item);
      case DiffLine(kind: LineKind.added):
        added.add(item);
    }
  }
  addChanges();
  return FilePage(
    newLines,
    oldLines: oldLines,
    gaps: gaps,
    unfinished: unfinished,
  );
}

CodeLine _line(
  FileDiff diff,
  DiffLine line,
  List<List<HighlightToken>>? tokens,
  FileConflicts? conflicts, {
  bool isOld = false,
}) => CodeLine(
  line.text,
  number: isOld ? line.oldNumber : line.newNumber ?? line.oldNumber,
  kind: line.kind,
  conflict: conflicts?.at(oldNumber: line.oldNumber, newNumber: line.newNumber),
  spans: _spans(
    tokens,
    line.newNumber,
    // The content, and so the colours, do not count this character.
    shift: line.text.length - withoutMark(line.text).length,
  ),
  findNewParts: line.kind == LineKind.added
      ? () => diff.newPartsOf(line)
      : null,
);

List<CodeSpan> _spans(
  List<List<HighlightToken>>? tokens,
  int? number, {
  int shift = 0,
}) => [
  if (number != null && tokens != null && number <= tokens.length)
    for (final (:start, :end, :scope) in tokens[number - 1])
      CodeSpan(start + shift, end + shift, scope),
];

/// Every [DiffLine] and [Gap] to show, in order.
Iterable<Object> _items(
  FileDiff diff,
  List<String>? content,
  Map<int, Shown> shown, {
  required bool showsAll,
}) sync* {
  final blocks = diff.blocks;
  if (blocks.isEmpty) return;
  // The first line that has not been handled yet.
  var oldNumber = 1, newNumber = 1;
  for (var index = 0; index <= blocks.length; index++) {
    final block = index < blocks.length ? blocks[index] : null;
    // How long the file goes on is known only with its content.
    final end = block?.newStart ?? (content?.length ?? 0) + 1;
    final count = end - newNumber;
    if (count > 0) {
      final offset = oldNumber - newNumber;
      Iterable<DiffLine> unchanged(int from, int to) => [
        for (var number = from; number < to; number++)
          DiffLine(
            LineKind.context,
            content![number - 1],
            oldNumber: number + offset,
            newNumber: number,
          ),
      ];
      final isAll = showsAll && content != null;
      final wanted = isAll
          ? (top: count, bottom: 0)
          : content == null
          ? null
          : shown[index];
      final top = math.min(wanted?.top ?? 0, count);
      final bottom = math.min(wanted?.bottom ?? 0, count - top);
      yield* unchanged(newNumber, newNumber + top);
      if (top + bottom < count) {
        yield Gap(
          index: index,
          count: count,
          hidden: count - top - bottom,
          isFirst: index == 0,
          isLast: block == null,
        );
      }
      yield* unchanged(end - bottom, end);
      if (top + bottom == count && !isAll) {
        yield Gap(
          index: index,
          count: count,
          hidden: 0,
          isFirst: index == 0,
          isLast: block == null,
        );
      }
    }
    if (block == null) return;
    yield* block.lines;
    oldNumber = block.oldStart + block.lines.where(_isOld).length;
    newNumber = block.newStart + block.lines.where(_isNew).length;
  }
}

bool _isOld(DiffLine line) => line.oldNumber != null;
bool _isNew(DiffLine line) => line.newNumber != null;
