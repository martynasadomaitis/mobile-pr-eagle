import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import '../../core/models.dart';

/// A changed file of a made-up pull request.
class DemoFile {
  DemoFile(
    this.file, {
    List<String> Function()? lines,
    this.endsWithBreak = true,
    this.commentCount = 0,
    this.binary = const {},
  }) : _build = lines ?? (() => []);

  final ChangedFile file;
  final bool endsWithBreak;

  /// How many comments to make up for it.
  final int commentCount;
  final List<String> Function() _build;

  /// The versions of a file that is not text.
  final Map<FileSide, Uint8List> binary;

  /// The whole file with its changes. Like in a diff, every line starts with a
  /// space, a plus or a minus. Built when needed, because some are very long.
  late final List<String> _lines = _build();

  /// Every run of added or of removed lines.
  List<FileLines> get changes {
    final changes = <FileLines>[];
    var oldNumber = 1, newNumber = 1;
    for (final line in _lines) {
      final sign = line[0];
      if (sign != ' ') {
        final side = sign == '-' ? FileSide.old : FileSide.now;
        final number = sign == '-' ? oldNumber : newNumber;
        final before = changes.lastOrNull;
        if (before != null &&
            before.side == side &&
            before.last == number - 1) {
          changes.last = (side: side, first: before.first, last: number);
        } else {
          changes.add((side: side, first: number, last: number));
        }
      }
      if (sign != '+') oldNumber++;
      if (sign != '-') newNumber++;
    }
    return changes;
  }

  /// The changed file.
  String get content => _textOf(FileSide.now);

  Uint8List bytesOf(FileSide side) =>
      binary[side] ?? utf8.encode(_textOf(side));

  String _textOf(FileSide side) {
    final others = side == FileSide.old ? '+' : '-';
    final lines = [
      for (final line in _lines)
        if (line[0] != others) line.substring(1),
    ];
    if (lines.isEmpty) return '';
    return lines.join('\n') + (endsWithBreak ? '\n' : '');
  }

  /// What another branch did to the old file: it replaced a word everywhere, or
  /// deleted the file.
  String destinationDiff(({String word, String now})? replaced) {
    final path = file.oldPath ?? file.path;
    final old = [
      for (final line in _lines)
        if (line[0] != '+') line.substring(1),
    ];
    final lines = <String>[], added = <String>[];
    for (final text in old) {
      final now = replaced == null
          ? null
          : text.replaceAll(replaced.word, replaced.now);
      if (now == text) {
        lines.addAll(added);
        added.clear();
        lines.add(' $text');
      } else {
        lines.add('-$text');
        if (now != null) added.add('+$now');
      }
    }
    return DemoFile(
      ChangedFile(
        path: path,
        change: replaced == null ? FileChange.deleted : FileChange.modified,
        fingerprint: '',
      ),
      lines: () => lines..addAll(added),
      endsWithBreak: endsWithBreak,
    ).diff();
  }

  /// The changes in Git's unified format, with [around] unchanged lines around
  /// each one.
  String diff({int around = 3}) {
    final from = file.change == FileChange.added
        ? '/dev/null'
        : 'a/${file.oldPath ?? file.path}';
    final to = file.change == FileChange.deleted
        ? '/dev/null'
        : 'b/${file.path}';
    final out = StringBuffer(
      'diff --git a/${file.oldPath ?? file.path} b/${file.path}\n',
    );
    if (file.isBinary) {
      out.write('Binary files $from and $to differ\n');
      return '$out';
    }
    final blocks = <(int, int)>[];
    for (final (index, line) in _lines.indexed) {
      if (line[0] == ' ') continue;
      final start = math.max(0, index - around);
      final end = math.min(_lines.length, index + around + 1);
      if (blocks.isNotEmpty && blocks.last.$2 >= start) {
        blocks.last = (blocks.last.$1, end);
      } else {
        blocks.add((start, end));
      }
    }
    if (blocks.isNotEmpty) out.write('--- $from\n+++ $to\n');
    final ends = endsWithBreak
        ? const <int>{}
        : {
            _lines.lastIndexWhere((line) => line[0] != '+'),
            _lines.lastIndexWhere((line) => line[0] != '-'),
          };
    var at = 0, oldNumber = 1, newNumber = 1;
    void count(int end, void Function(String line)? also) {
      for (; at < end; at++) {
        if (_lines[at][0] != '+') oldNumber++;
        if (_lines[at][0] != '-') newNumber++;
        also?.call(_lines[at]);
      }
    }

    // Without lines, Git gives the number of the line before.
    String range(int start, int count) =>
        '${count == 0 ? start - 1 : start},$count';
    for (final (start, end) in blocks) {
      count(start, null);
      final oldStart = oldNumber, newStart = newNumber;
      final body = StringBuffer();
      count(end, (line) {
        body.write('$line\n');
        if (ends.contains(at)) body.write('\\ No newline at end of file\n');
      });
      out
        ..write('@@ -${range(oldStart, oldNumber - oldStart)} ')
        ..write('+${range(newStart, newNumber - newStart)} @@\n')
        ..write(body);
    }
    return '$out';
  }
}

/// A file with contents written by hand, without the first empty line.
DemoFile writtenFile(
  String path,
  String source, {
  FileChange change = FileChange.modified,
  String? oldPath,
  bool endsWithBreak = true,
}) {
  final lines = source.split('\n').sublist(1);
  int count(String sign) => lines.where((line) => line.startsWith(sign)).length;
  final added = count('+'), removed = count('-');
  return DemoFile(
    ChangedFile(
      path: path,
      oldPath: oldPath,
      change: change,
      fingerprint: '$path+$added-$removed',
      lines: (added: added, removed: removed),
    ),
    lines: () => lines,
    endsWithBreak: endsWithBreak,
  );
}

/// A file with made-up code that has [added] and [removed] lines. At least
/// [length] lines are unchanged, unless the whole file is new or deleted.
DemoFile generatedFile(
  String path,
  int added,
  int removed, {
  FileChange change = FileChange.modified,
  int comments = 0,
  String? oldPath,
  int length = 60,
  String lineBreak = '',
}) => DemoFile(
  ChangedFile(
    path: path,
    oldPath: oldPath,
    change: change,
    fingerprint: '$oldPath>$path+$added-$removed',
    lines: (added: added, removed: removed),
  ),
  commentCount: comments,
  lines: () {
    final isWhole = change == FileChange.added || change == FileChange.deleted;
    final unchanged = isWhole ? 0 : math.max(length, added + removed);
    final codeLine = switch (path.split('.').last) {
      'json' => _jsonLine,
      'ts' || 'tsx' => _typeScriptLine,
      _ => _textLine,
    };
    final lines = <String>[];
    var number = 0;
    void add(String sign, int count, String version) {
      for (var i = 0; i < count; i++) {
        lines.add('$sign${codeLine(number + i, version)}$lineBreak');
      }
    }

    // Spreads the changes over the file.
    final parts = isWhole ? 1 : ((added + removed) / 12).ceil().clamp(1, 40);
    int share(int total, int part) =>
        total * (part + 1) ~/ parts - total * part ~/ parts;
    for (var part = 0; part < parts; part++) {
      final before = share(unchanged, part);
      add(' ', before, 'attempt');
      number += before;
      final minus = share(removed, part), plus = share(added, part);
      add('-', minus, 'retry');
      add('+', plus, 'attempt');
      number += math.max(minus, plus);
    }
    if (!isWhole) add(' ', 12, 'attempt');
    return lines;
  },
);

DemoFile binaryFile(String path, {Uint8List? old, Uint8List? now}) => DemoFile(
  ChangedFile(
    path: path,
    change: old == null
        ? FileChange.added
        : now == null
        ? FileChange.deleted
        : FileChange.modified,
    fingerprint: '$path binary',
    isBinary: true,
  ),
  binary: {FileSide.old: ?old, FileSide.now: ?now},
);

/// Line [n] of a TypeScript file. Every seventh function has a long line.
String _typeScriptLine(int n, String name) {
  final id = n ~/ 6;
  return switch (n % 6) {
    0 => 'export function check$id(hook: Hook, $name = $id): boolean {',
    1 => '  const label = `hook \${hook.id} $name \${$name}`; // for the log',
    2 when id % 7 == 3 =>
      '  if (!hook.enabled || hook.deletedAt) return log.warn(label, '
          "{ reason: 'inactive', $name, limit: MAX_ATTEMPTS, url: hook.url });",
    2 => '  if (!hook.enabled) return false;',
    3 => '  return $name * $id < 1_000 && label.length > 0;',
    4 => '}',
    _ => '',
  };
}

String _jsonLine(int n, String name) => switch (n % 5) {
  0 => '    "node_modules/package-${n ~/ 5}": {',
  1 => '      "version": "${name.length}.${n % 13}.${n % 7}",',
  2 => '      "resolved": "https://example.com/$name-${n ~/ 5}.tgz",',
  3 => '      "license": "MIT"',
  _ => '    },',
};

String _textLine(int n, String name) =>
    n % 4 == 3 ? '' : 'Line ${n + 1} explains every $name in plain words.';
