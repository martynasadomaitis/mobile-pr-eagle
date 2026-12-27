import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import 'diff.dart';

/// Lines that both branches changed in different ways since they parted.
class Conflict {
  Conflict._({
    required this.oldFirst,
    required this.oldEnd,
    required this.newFirst,
    required this.newEnd,
    required this.others,
  });

  /// The lines before the change, up to but without [oldEnd].
  final int oldFirst;
  final int oldEnd;

  /// The lines of the changed file, up to but without [newEnd]. There are none
  /// when the pull request only removed something.
  final int newFirst;
  final int newEnd;

  /// What the other branch has there.
  final List<String> others;
}

/// The conflicts in one file.
class FileConflicts {
  FileConflicts(this.all, {this.isDeletedThere = false}) {
    for (final each in all) {
      for (var i = each.oldFirst; i < each.oldEnd; i++) {
        _old[i] = each;
      }
      for (var i = each.newFirst; i < each.newEnd; i++) {
        _now[i] = each;
      }
    }
  }

  static final none = FileConflicts(const []);

  /// In the order of the file.
  final List<Conflict> all;

  /// Whether the other branch no longer has a file with this name. That is a
  /// conflict about the whole file.
  final bool isDeletedThere;

  final _old = <int, Conflict>{};
  final _now = <int, Conflict>{};

  /// The conflict that a line is part of. A line that is still there goes by
  /// its number in the changed file.
  Conflict? at({int? oldNumber, int? newNumber}) =>
      newNumber != null ? _now[newNumber] : _old[oldNumber];
}

/// Finds where two diffs of the same old file are in conflict: [ours] of the
/// pull request, and [theirs] of the branch that it goes to. Like Git, it also
/// counts changes that only touch each other.
FileConflicts findConflicts(FileDiff ours, FileDiff theirs) {
  if (theirs.deletesFile && !ours.deletesFile) {
    return FileConflicts(const [], isDeletedThere: true);
  }
  final a = _changesOf(ours), b = _changesOf(theirs);
  final places = <({int start, int end})>[];
  var i = 0, j = 0;
  while (i < a.length && j < b.length) {
    final our = a[i], their = b[j];
    if (our.end < their.start) {
      i++;
      continue;
    }
    if (their.end < our.start) {
      j++;
      continue;
    }
    final isSame =
        our.start == their.start &&
        our.end == their.end &&
        listEquals(our.added, their.added);
    if (!isSame) {
      final start = math.min(our.start, their.start);
      final end = math.max(our.end, their.end);
      final last = places.lastOrNull;
      if (last != null && start <= last.end) {
        places.last = (start: last.start, end: math.max(last.end, end));
      } else {
        places.add((start: start, end: end));
      }
    }
    if (our.end >= their.end) j++;
    if (their.end >= our.end) i++;
  }

  // Every line of a conflict was changed by at least one of the branches, so
  // the diffs have its text.
  final oldText = {
    for (final change in a.followedBy(b))
      for (final (index, text) in change.removed.indexed)
        change.start + index: text,
  };
  final found = <Conflict>[];
  // Both lists have the order of the file, so one pass finds what is in each
  // place.
  i = j = 0;
  for (final (:start, :end) in places) {
    while (a[i].start < start) {
      i++;
    }
    final first = a[i];
    final our = [for (; i < a.length && a[i].end <= end; i++) a[i]];
    while (b[j].start < start) {
      j++;
    }
    final their = [for (; j < b.length && b[j].end <= end; j++) b[j]];
    List<String> version(List<_Change> changes) {
      final lines = <String>[];
      var at = start;
      void keepTo(int next) {
        for (; at < next; at++) {
          lines.add(oldText[at] ?? '');
        }
      }

      for (final change in changes) {
        keepTo(change.start);
        lines.addAll(change.added);
        at = change.end;
      }
      keepTo(end);
      return lines;
    }

    final here = version(our), there = version(their);
    if (listEquals(here, there)) continue;
    // What both have at the start and at the end is not in conflict.
    final shorter = math.min(here.length, there.length);
    var before = 0, after = 0;
    while (before < shorter && here[before] == there[before]) {
      before++;
    }
    while (after < shorter - before &&
        here[here.length - 1 - after] == there[there.length - 1 - after]) {
      after++;
    }
    final newStart = first.newStart - (first.start - start);
    found.add(
      Conflict._(
        oldFirst: start,
        oldEnd: end,
        newFirst: newStart + before,
        newEnd: newStart + here.length - after,
        others: there.sublist(before, there.length - after),
      ),
    );
  }
  return FileConflicts(found);
}

/// Lines from [start] up to but without [end] in the old file that became
/// [added], which starts at [newStart] in the new one.
typedef _Change = ({
  int start,
  int end,
  int newStart,
  List<String> removed,
  List<String> added,
});

List<_Change> _changesOf(FileDiff diff) {
  final changes = <_Change>[];
  for (final block in diff.blocks) {
    var oldNumber = block.oldStart, newNumber = block.newStart;
    var removed = <String>[], added = <String>[];
    void end() {
      if (removed.isEmpty && added.isEmpty) return;
      changes.add((
        start: oldNumber - removed.length,
        end: oldNumber,
        newStart: newNumber - added.length,
        removed: removed,
        added: added,
      ));
      removed = [];
      added = [];
    }

    for (final DiffLine(:kind, :text) in block.lines) {
      switch (kind) {
        case LineKind.context:
          end();
          oldNumber++;
          newNumber++;
        case LineKind.removed:
          removed.add(text);
          oldNumber++;
        case LineKind.added:
          added.add(text);
          newNumber++;
      }
    }
    end();
  }
  return changes;
}
