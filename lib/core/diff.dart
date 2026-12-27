import 'line_changes.dart';

export 'line_changes.dart' show TextPart;

enum LineKind { context, added, removed }

/// One line of a diff.
class DiffLine {
  const DiffLine(
    this.kind,
    this.text, {
    this.oldNumber,
    this.newNumber,
    this.endsFile = false,
  });

  final LineKind kind;

  /// Without the line break. Windows files keep a carriage return at the end.
  final String text;

  /// The line's number before the change, or null for an added line.
  final int? oldNumber;

  /// The line's number after the change, or null for a removed line.
  final int? newNumber;

  /// Whether the file ends here without a line break.
  final bool endsFile;
}

/// Changed lines that are close together, with a few unchanged ones around.
class DiffBlock {
  const DiffBlock({
    required this.oldStart,
    required this.newStart,
    required this.lines,
  });

  /// The numbers of the first line, before and after the change. In a file
  /// without lines this is 1.
  final int oldStart;
  final int newStart;
  final List<DiffLine> lines;
}

/// What changed in one file.
class FileDiff {
  FileDiff(this.blocks, {this.isBinary = false, this.deletesFile = false});

  /// In the order of the file. Empty when only the name changed.
  final List<DiffBlock> blocks;

  /// Whether the file is not text. Git then says only that it changed.
  final bool isBinary;

  /// Whether the file is gone after the change.
  final bool deletesFile;

  static final _blockHeader = RegExp(
    r'^@@ -(\d+)(?:,(\d+))? \+(\d+)(?:,(\d+))? @@',
  );

  /// Reads the first file of a diff in Git's unified format. Throws a
  /// [FormatException] when the diff cannot be read.
  factory FileDiff.parse(String source) {
    final lines = splitLines(source);
    final blocks = <DiffBlock>[];
    var isBinary = false, deletesFile = false;
    for (var i = 0; i < lines.length; i++) {
      final line = lines[i];
      // The next file.
      if (i > 0 && line.startsWith('diff ')) break;
      if (!line.startsWith('@@')) {
        isBinary |=
            line == 'GIT binary patch' ||
            line.startsWith('Binary files ') && line.endsWith(' differ');
        deletesFile |=
            line == '+++ /dev/null' || line.startsWith('deleted file mode ');
        continue;
      }
      final header = _blockHeader.firstMatch(line);
      if (header == null) throw FormatException('Not a diff block', line);
      int count(int group) => int.parse(header[group] ?? '1');
      // Without lines, the number is that of the line before the block.
      int start(int group, int count) =>
          int.parse(header[group]!) + (count == 0 ? 1 : 0);
      var oldLeft = count(2), newLeft = count(4);
      final oldStart = start(1, oldLeft), newStart = start(3, newLeft);
      var oldNumber = oldStart, newNumber = newStart;
      final block = <DiffLine>[];
      // Counting lines tells a removed "-- text" from the header "--- text".
      while (oldLeft > 0 || newLeft > 0) {
        if (++i >= lines.length) throw const FormatException('Diff cut short');
        final line = lines[i];
        // Some tools leave out the space of an empty unchanged line.
        final sign = line.isEmpty ? ' ' : line[0];
        final text = line.isEmpty ? '' : line.substring(1);
        switch (sign) {
          case '+':
            block.add(DiffLine(LineKind.added, text, newNumber: newNumber++));
            newLeft--;
          case '-':
            block.add(DiffLine(LineKind.removed, text, oldNumber: oldNumber++));
            oldLeft--;
          case ' ':
            block.add(
              DiffLine(
                LineKind.context,
                text,
                oldNumber: oldNumber++,
                newNumber: newNumber++,
              ),
            );
            oldLeft--;
            newLeft--;
          case r'\':
            _endFile(block);
          default:
            throw FormatException('Not a diff line', line);
        }
      }
      if (i + 1 < lines.length && lines[i + 1].startsWith(r'\')) {
        _endFile(block);
        i++;
      }
      blocks.add(
        DiffBlock(oldStart: oldStart, newStart: newStart, lines: block),
      );
    }
    return FileDiff(blocks, isBinary: isBinary, deletesFile: deletesFile);
  }

  static void _endFile(List<DiffLine> block) {
    if (block.isEmpty) throw const FormatException('Not a diff line');
    final last = block.removeLast();
    block.add(
      DiffLine(
        last.kind,
        last.text,
        oldNumber: last.oldNumber,
        newNumber: last.newNumber,
        endsFile: true,
      ),
    );
  }

  /// The changes that added lines belong to, and their place in them.
  late final Map<DiffLine, (Replacement, int)> _replacements = _pairUp();

  Map<DiffLine, (Replacement, int)> _pairUp() {
    final found = <DiffLine, (Replacement, int)>{};
    final removed = <String>[], added = <DiffLine>[];
    void end() {
      if (removed.isNotEmpty && added.isNotEmpty) {
        final change = Replacement(
          [...removed],
          [for (final line in added) line.text],
        );
        for (final (index, line) in added.indexed) {
          found[line] = (change, index);
        }
      }
      removed.clear();
      added.clear();
    }

    for (final block in blocks) {
      for (final line in block.lines) {
        switch (line.kind) {
          case LineKind.context:
            end();
          case LineKind.removed:
            // These replace something else than the lines added so far.
            if (added.isNotEmpty) end();
            removed.add(line.text);
          case LineKind.added:
            added.add(line);
        }
      }
      end();
    }
    return found;
  }

  /// What is new inside an added line that replaced a similar one. Empty when
  /// all of it is new.
  List<TextPart> newPartsOf(DiffLine line) {
    final place = _replacements[line];
    if (place == null) return const [];
    final (change, index) = place;
    return change.newPartsOf(index);
  }

  /// The number of an old line in the changed file. A removed line gives the
  /// number of the line before it, which can be 0.
  int newNumberAt(int oldNumber) {
    var shift = 0;
    for (final block in blocks) {
      if (oldNumber < block.oldStart) break;
      var oldEnd = block.oldStart, newEnd = block.newStart;
      for (final DiffLine(oldNumber: old, newNumber: now) in block.lines) {
        if (old == oldNumber) return now ?? newEnd - 1;
        if (old != null) oldEnd++;
        if (now != null) newEnd++;
      }
      shift = newEnd - oldEnd;
    }
    return oldNumber + shift;
  }

  /// Whether this diff leads to [content], the lines of the changed file.
  bool leadsTo(List<String> content) {
    for (final block in blocks) {
      for (final DiffLine(:newNumber, :text) in block.lines) {
        if (newNumber == null) continue;
        if (newNumber > content.length) return false;
        final expected = newNumber == 1 ? withoutMark(text) : text;
        if (content[newNumber - 1] != expected) return false;
      }
    }
    return true;
  }
}

/// Leaves out the invisible byte order mark that some files start with.
String withoutMark(String text) =>
    text.startsWith('\uFEFF') ? text.substring(1) : text;

/// The lines of a file. A line break at the end does not start another line.
List<String> splitLines(String content) {
  final lines = withoutMark(content).split('\n');
  if (lines.last.isEmpty) lines.removeLast();
  return lines;
}
