import 'dart:convert';

/// Splits a diff of many files, in Git's unified format, into one for each. The
/// keys are the paths after the change, or before it for deleted files.
Map<String, String> splitDiff(String source) {
  final files = <String, String>{};
  // Lines of code start with a space, a plus or a minus.
  final starts = [
    for (final match in _start.allMatches(source)) match.start,
    source.length,
  ];
  for (var i = 0; i + 1 < starts.length; i++) {
    final diff = source.substring(starts[i], starts[i + 1]);
    if (_pathOf(diff) case final path?) files[path] = diff;
  }
  return files;
}

final _start = RegExp('^diff --git ', multiLine: true);

String? _pathOf(String diff) {
  String? before, after;
  final lines = diff.split('\n');
  for (final line in lines.skip(1)) {
    if (line.startsWith('@@')) break;
    if (line.startsWith('rename to ')) return _unquoted(line.substring(10));
    if (line.startsWith('--- ')) before = _withoutSide(line.substring(4));
    if (line.startsWith('+++ ')) after = _withoutSide(line.substring(4));
  }
  if (after ?? before case final path?) return path;
  // Without lines, as in a binary file, only `a/path b/path` has the path.
  final both = lines.first.substring('diff --git '.length);
  return both.length.isOdd
      ? _withoutSide(both.substring(both.length ~/ 2 + 1))
      : null;
}

/// Leaves out `a/` or `b/`. Gives null for `/dev/null`.
String? _withoutSide(String name) {
  final path = _unquoted(name);
  return path == '/dev/null' ? null : path.substring(2);
}

/// Git ends some names with a tab, and quotes those with unusual characters.
String _unquoted(String name) {
  final path = name.endsWith('\t') ? name.substring(0, name.length - 1) : name;
  if (path.length < 2 || !path.startsWith('"') || !path.endsWith('"')) {
    return path;
  }
  final bytes = <int>[];
  final text = utf8.encode(path.substring(1, path.length - 1));
  for (var i = 0; i < text.length; i++) {
    if (text[i] != 0x5c || i + 1 == text.length) {
      bytes.add(text[i]);
      continue;
    }
    final next = String.fromCharCode(text[++i]);
    if ('0123'.contains(next) && i + 2 < text.length) {
      bytes.add(int.parse(String.fromCharCodes(text, i, i + 3), radix: 8));
      i += 2;
    } else {
      bytes.add(_escapes[next] ?? next.codeUnitAt(0));
    }
  }
  return utf8.decode(bytes, allowMalformed: true);
}

const _escapes = {'a': 7, 'b': 8, 't': 9, 'n': 10, 'v': 11, 'f': 12, 'r': 13};

/// Stays the same until the diff changes. Where the changed lines are does not
/// matter, because that also depends on changes that are not part of this.
String fingerprintOf(String diff) {
  final lines = diff.split('\n');
  final hasLines = lines.any((line) => line.startsWith('@@'));
  // FNV-1a. Dart's own hash codes can differ after an update.
  var hash = 0xcbf29ce484222325;
  for (final line in lines) {
    // The content of a binary file only shows in its id.
    if (hasLines && line.startsWith('index ')) continue;
    for (final unit in (line.startsWith('@@') ? '@@' : line).codeUnits) {
      hash = (hash ^ unit) * 0x100000001b3;
    }
    hash = (hash ^ 10) * 0x100000001b3;
  }
  return hash.toRadixString(16);
}
