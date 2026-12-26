import 'dart:math' as math;
import 'dart:typed_data';

/// The characters of a text from [start] up to [end].
typedef TextPart = ({int start, int end});

/// Removed lines and the added lines that took their place.
class Replacement {
  Replacement(this._removed, this._added);

  /// Comparing more would be noticeable while scrolling.
  static const _mostPairs = 10000;
  static const _mostCharacters = 10000000;

  /// Finding the words of a longer line would take too long.
  static const _longestInWords = 50000;

  final List<String> _removed;
  final List<String> _added;

  /// What is new inside the added line at [index]. Empty for a line that is new
  /// as a whole, and for one that only lost something.
  List<TextPart> newPartsOf(int index) {
    if (_matched case final matched?) return matched[index];
    // Such large changes often do the same to every line.
    if (index >= _removed.length) return const [];
    final old = _removed[index], now = _added[index];
    return math.max(old.length, now.length) > _longestInWords
        ? _compareEnds(old, now)
        : _compare(_Line(old), _Line(now)).parts;
  }

  /// Null when there is too much to compare every line with every other.
  late final List<List<TextPart>>? _matched = _match();

  List<List<TextPart>>? _match() {
    int size(List<String> lines) =>
        lines.fold(0, (sum, line) => sum + line.length);
    if (_removed.length * _added.length > _mostPairs ||
        size(_removed) * size(_added) > _mostCharacters ||
        _removed.followedBy(_added).any((l) => l.length > _longestInWords)) {
      return null;
    }
    final old = [for (final text in _removed) _Line(text)];
    final now = [for (final text in _added) _Line(text)];
    final pairs = [
      for (final before in old)
        [for (final after in now) _compare(before, after)],
    ];
    final parts = List.filled(now.length, const <TextPart>[]);
    // The pairs, in order, that have the most text in common.
    for (final (i, j) in bestMatches(
      old.length,
      now.length,
      (i, j) => pairs[i][j].common,
    )) {
      parts[j] = pairs[i][j].parts;
    }
    return parts;
  }
}

/// A line cut into words, spaces and single signs.
class _Line {
  _Line(this.text)
    : words = [for (final match in _word.allMatches(text)) match[0]!] {
    var at = 0;
    starts = [for (final word in words) (at += word.length) - word.length, at];
  }

  /// Cuts `maxRetryCount` into three words, so that one of them can change.
  static final _word = RegExp(
    r'\p{Lu}?\p{Ll}+|\p{Lu}+(?!\p{Ll})|[\p{L}\p{M}]+|\p{N}+|\s+|.',
    unicode: true,
    dotAll: true,
  );

  final String text;
  final List<String> words;

  /// Where each word starts, and the end of the text.
  late final List<int> starts;

  late final int letters = _lettersIn(text);
}

final _spaces = RegExp(r'\s+');

/// How many characters are not spaces.
int _lettersIn(String text) => text.replaceAll(_spaces, '').length;

/// The parts of [now] that are not in [old], and how many characters both have
/// in common. Nothing when the lines are too different to be the same line.
({List<TextPart> parts, int common}) _compare(_Line old, _Line now) {
  const different = (parts: <TextPart>[], common: 0);
  if (old.letters == 0 || now.letters == 0) return different;
  final a = old.words, b = now.words;
  // What both start and end with needs no search.
  final shorter = math.min(a.length, b.length);
  var start = 0, end = 0;
  while (start < shorter && a[start] == b[start]) {
    start++;
  }
  while (end < shorter - start &&
      a[a.length - 1 - end] == b[b.length - 1 - end]) {
    end++;
  }
  final oldCount = a.length - start - end, newCount = b.length - start - end;
  final matches = [
    // Longer lines are data, where words in common say little.
    if (oldCount * newCount <= 10000)
      for (final (i, j) in bestMatches(oldCount, newCount, (i, j) {
        final word = a[start + i];
        if (word != b[start + j]) return 0;
        return word.trim().isEmpty ? 1 : 2 * word.length;
      }))
        (start + i, start + j),
    (a.length - end, b.length - end),
  ];

  final parts = <TextPart>[];
  var i = start, j = start;
  for (final (nextI, nextJ) in matches) {
    final part = _newPart(
      old.text.substring(old.starts[i], old.starts[nextI]),
      now.text,
      now.starts[j],
      now.starts[nextJ],
    );
    if (part != null) {
      final last = parts.lastOrNull;
      // Words that changed next to each other read as one change.
      if (last != null &&
          now.text.substring(last.end, part.start).trim().isEmpty) {
        parts.last = (start: last.start, end: part.end);
      } else {
        parts.add(part);
      }
    }
    i = nextI + 1;
    j = nextJ + 1;
  }
  final common = parts.fold(
    now.letters,
    (sum, part) => sum - _lettersIn(now.text.substring(part.start, part.end)),
  );
  // Half of the text has to be the same.
  if (common * 4 < old.letters + now.letters) return different;
  return (parts: parts, common: common);
}

/// Everything between the first and the last difference of two very long lines.
/// Like in [_compare], half of the text has to be the same.
List<TextPart> _compareEnds(String old, String now) {
  final shorter = math.min(old.length, now.length);
  var start = 0, end = 0;
  while (start < shorter && old.codeUnitAt(start) == now.codeUnitAt(start)) {
    start++;
  }
  while (end < shorter - start &&
      old.codeUnitAt(old.length - 1 - end) ==
          now.codeUnitAt(now.length - 1 - end)) {
    end++;
  }
  // Never cuts through an emoji.
  if (_isSecondHalf(now, start)) start--;
  if (_isSecondHalf(now, now.length - end)) end--;
  if ((start + end) * 4 < old.length + now.length ||
      start + end == now.length) {
    return const [];
  }
  return [(start: start, end: now.length - end)];
}

/// What is new between [start] and [end] in [text], where [old] was before.
TextPart? _newPart(String old, String text, int start, int end) {
  final shorter = math.min(old.length, end - start);
  var same = 0, sameAtEnd = 0;
  while (same < shorter && old[same] == text[start + same]) {
    same++;
  }
  while (sameAtEnd < shorter - same &&
      old[old.length - 1 - sameAtEnd] == text[end - 1 - sameAtEnd]) {
    sameAtEnd++;
  }
  // Only lost something, such as the s of a plural.
  if (same + sameAtEnd == end - start) return null;
  // Only got something. Never cuts through an emoji.
  if (same + sameAtEnd == old.length &&
      !_isSecondHalf(text, start + same) &&
      !_isSecondHalf(text, end - sameAtEnd)) {
    return (start: start + same, end: end - sameAtEnd);
  }
  return (start: start, end: end);
}

bool _isSecondHalf(String text, int at) =>
    at < text.length && (text.codeUnitAt(at) & 0xFC00) == 0xDC00;

/// Pairs items of two lists without changing their order, so that the sum of
/// [gain] is as high as possible. Items with a gain of 0 are never a pair.
List<(int, int)> bestMatches(
  int oldCount,
  int newCount,
  int Function(int i, int j) gain,
) {
  if (oldCount == 0 || newCount == 0) return const [];
  final width = newCount + 1;
  // The highest sum for the items from (i, j) on.
  final sums = Int32List((oldCount + 1) * width);
  final gains = Int32List(oldCount * width);
  for (var i = oldCount - 1; i >= 0; i--) {
    for (var j = newCount - 1; j >= 0; j--) {
      final at = i * width + j;
      final own = gains[at] = gain(i, j);
      var sum = math.max(sums[at + width], sums[at + 1]);
      if (own > 0) sum = math.max(sum, own + sums[at + width + 1]);
      sums[at] = sum;
    }
  }
  final matches = <(int, int)>[];
  var i = 0, j = 0;
  while (i < oldCount && j < newCount) {
    final at = i * width + j;
    if (gains[at] > 0 && sums[at] == gains[at] + sums[at + width + 1]) {
      matches.add((i++, j++));
    } else if (sums[at] == sums[at + 1]) {
      j++;
    } else {
      i++;
    }
  }
  return matches;
}
