import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:markdown/markdown.dart';

import 'line_changes.dart';
import 'models.dart';

/// The blocks of a Markdown text, such as paragraphs, lists and tables. Knows
/// what Bitbucket adds to the language.
List<Node> parseMarkdown(String source) => Document(
  blockSyntaxes: const [_HtmlAsText()],
  inlineSyntaxes: [
    _Hidden(_comment),
    _BitbucketEmoji(),
    _Hidden(_attributes),
    EmojiSyntax(),
  ],
  extensionSet: ExtensionSet.gitHubFlavored,
  encodeHtml: false,
).parseLines(const LineSplitter().convert(source));

/// A part of a Markdown document that is compared as a whole. Every item of a
/// list is one, because lists can be long.
class MarkdownBlock {
  MarkdownBlock(this.node, {this.isItem = false})
    : _content = _contentOf(node, isItem: isItem) {
    _simplify(node);
  }

  final Element node;
  final bool isItem;

  /// What to draw.
  late final List<Node> nodes = [node];

  /// The same for blocks that look the same, however their source is typed.
  /// Leaves out where the images are.
  final String _content;

  /// Where the images are, as typed.
  late final List<String> _images = _imagesIn(node).toList();

  static final _spaces = RegExp(r'\s+');

  /// Drawing more pieces of text in one paragraph takes very long.
  static const _mostPieces = 2000;

  /// Leaves out the bold text, links and so on of a paragraph with very many.
  static void _simplify(Element element) {
    final children = element.children;
    if (children == null) return;
    if (element.tag == 'p' && children.length > _mostPieces) {
      final text = element.textContent;
      children
        ..clear()
        ..add(Text(text));
      return;
    }
    children.whereType<Element>().forEach(_simplify);
  }

  static Iterable<String> _imagesIn(Element element) sync* {
    if (element.tag == 'img') yield element.attributes['src'] ?? '';
    for (final child in element.children ?? const <Node>[]) {
      if (child is Element) yield* _imagesIn(child);
    }
  }

  static String _contentOf(Element block, {required bool isItem}) {
    final content = StringBuffer();
    // Signs that nobody types, so that typed HTML differs from formatted text.
    void add(Node node, {bool isCode = false}) {
      if (node is! Element) {
        final text = node.textContent;
        content.write(isCode ? text : text.replaceAll(_spaces, ' '));
        return;
      }
      final children = node.children ?? const [];
      content.write('\u0001${node.tag}');
      for (final MapEntry(:key, :value) in node.attributes.entries) {
        // The language of a code block does not show. The number of an item
        // changes with every item that is added above it.
        if (node.tag == 'code' && key == 'class') continue;
        if (node.tag == 'img' && key == 'src') continue;
        if (isItem && identical(node, block) && key == 'start') continue;
        content.write('\u0002$key=$value');
      }
      content.write('\u0003');
      for (final (index, child) in children.indexed) {
        if (node.tag == 'li' && child is Element && child.tag == 'p') {
          // An empty line between any two items makes a paragraph of each one,
          // which looks the same.
          if (index > 0) content.write('\u0004');
          for (final part in child.children ?? const <Node>[]) {
            add(part);
          }
        } else {
          add(child, isCode: isCode || node.tag == 'pre');
        }
      }
      content.write('\u0005');
    }

    add(block);
    return content.toString();
  }
}

/// Reads a document without stopping the screen, because some take long.
Future<List<MarkdownBlock>> readInBackground(String source) =>
    compute(markdownBlocks, source, debugLabel: 'markdown');

List<MarkdownBlock> markdownBlocks(String source) {
  // Settings of a website generator, which are not Markdown.
  final text = source.replaceFirstMapped(
    _frontMatter,
    (match) => match[1] == null ? '' : '```\n${match[1]}\n```\n',
  );
  final blocks = <MarkdownBlock>[];
  void add(Node node) {
    if (node is! Element) return;
    final children = node.children ?? const [];
    switch (node.tag) {
      // The footnotes.
      case 'section':
        children.forEach(add);
      case 'ul' || 'ol':
        final first = int.tryParse(node.attributes['start'] ?? '') ?? 1;
        for (final (index, item) in children.indexed) {
          final list = Element(node.tag, [item]);
          if (node.tag == 'ol') list.attributes['start'] = '${first + index}';
          blocks.add(MarkdownBlock(list, isItem: true));
        }
      default:
        blocks.add(MarkdownBlock(node));
    }
  }

  parseMarkdown(text).forEach(add);
  return blocks;
}

/// Starts with a name or a comment. Anything else is text below a line.
final _frontMatter = RegExp(
  r'^---[ \t]*\r?\n(?:((?:#|[\w-]+[ \t]*:)[\s\S]*?)\r?\n)?---[ \t]*(?=\r?\n|$)',
);

/// The same block in both versions of a document, or one that only one version
/// has, or two that take the place of each other.
typedef BlockPair = ({MarkdownBlock? old, MarkdownBlock? now, bool isChanged});

/// Puts the blocks of two versions of a document beside each other. An image is
/// the same in both when [imageOf] gives the same for where it is.
List<BlockPair> compareBlocks(
  List<MarkdownBlock> old,
  List<MarkdownBlock> now, {
  Object Function(String source, FileSide side) imageOf = _asTyped,
}) {
  // Numbers are faster to compare than long texts.
  final numbers = <String, int>{};
  List<int> numbersOf(List<MarkdownBlock> blocks, FileSide side) => [
    for (final block in blocks)
      numbers.putIfAbsent(
        [
          block._content,
          for (final source in block._images) imageOf(source, side),
        ].join('\u0006'),
        () => numbers.length,
      ),
  ];
  final a = numbersOf(old, FileSide.old), b = numbersOf(now, FileSide.now);
  final matches = _match(
    a,
    b,
    // Long blocks say more about where they belong than short ones.
    lengths: [for (final block in old) 1 + block._content.length],
  );

  final pairs = <BlockPair>[];
  var i = 0, j = 0;
  for (final (nextI, nextJ) in matches.followedBy([(a.length, b.length)])) {
    while (i < nextI || j < nextJ) {
      pairs.add((
        old: i < nextI ? old[i++] : null,
        now: j < nextJ ? now[j++] : null,
        isChanged: true,
      ));
    }
    if (i == a.length || j == b.length) continue;
    pairs.add((old: old[i++], now: now[j++], isChanged: false));
  }
  return pairs;
}

String _asTyped(String source, FileSide side) => source;

/// The path in the repository of an image in the document at [document]. Null
/// when it leads to somewhere else, such as a website.
String? repositoryPath(String source, {required String document}) {
  final link = Uri.tryParse(source);
  if (link == null || link.hasScheme || link.hasAuthority) return null;
  final String path;
  try {
    // First, so that no `..` is left in the result.
    path = Uri.decodeComponent(link.path);
  } on Object {
    // A broken code for a character.
    return null;
  }
  // One that starts with a slash is from the top folder.
  final parts = path.startsWith('/')
      ? <String>[]
      : (document.split('/')..removeLast());
  for (final part in path.split('/')) {
    switch (part) {
      case '' || '.':
        break;
      case '..':
        if (parts.isEmpty) return null;
        parts.removeLast();
      default:
        parts.add(part);
    }
  }
  return path.isEmpty || path.endsWith('/') || parts.isEmpty
      ? null
      : parts.join('/');
}

/// Comparing more would take too long.
const _mostPairs = 1000000;

/// Pairs equal numbers of two lists without changing their order. [lengths] has
/// how much each one of [a] counts.
List<(int, int)> _match(
  List<int> a,
  List<int> b, {
  required List<int> lengths,
}) {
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
  final matches = [for (var i = 0; i < start; i++) (i, i)];
  if (oldCount * newCount <= _mostPairs) {
    matches.addAll([
      for (final (i, j) in bestMatches(
        oldCount,
        newCount,
        (i, j) => a[start + i] == b[start + j] ? lengths[start + i] : 0,
      ))
        (start + i, start + j),
    ]);
  } else {
    // First pairs what is only once in each, and then what is between these.
    final anchors = _onlyOnce(a, b, start: start, end: end);
    var i = start, j = start;
    for (final (nextI, nextJ) in [
      ...anchors,
      if (anchors.isNotEmpty) (a.length - end, b.length - end),
    ]) {
      matches.addAll([
        for (final (between, other) in _match(
          a.sublist(i, nextI),
          b.sublist(j, nextJ),
          lengths: lengths.sublist(i, nextI),
        ))
          (i + between, j + other),
        if (nextI < a.length - end) (nextI, nextJ),
      ]);
      i = nextI + 1;
      j = nextJ + 1;
    }
  }
  return matches
    ..addAll([for (var i = end; i > 0; i--) (a.length - i, b.length - i)]);
}

/// Pairs the numbers that both lists have once, as many as there are in the
/// same order. Leaves out what is before [start] and the last [end] ones.
List<(int, int)> _onlyOnce(
  List<int> a,
  List<int> b, {
  required int start,
  required int end,
}) {
  /// Where each number is, or null when it is there more than once.
  Map<int, int?> places(List<int> list) {
    final places = <int, int?>{};
    for (var i = start; i < list.length - end; i++) {
      places[list[i]] = places.containsKey(list[i]) ? null : i;
    }
    return places;
  }

  final inB = places(b);
  final pairs = [
    for (final MapEntry(key: number, value: i) in places(a).entries)
      if ((i, inB[number]) case (final i?, final j?)) (i, j),
  ];
  // The longest row of pairs with growing places. For each length, the pair
  // that a row can end with earliest.
  final ends = <int>[];
  final before = List<int?>.filled(pairs.length, null);
  for (final (index, (_, j)) in pairs.indexed) {
    var low = 0, high = ends.length;
    while (low < high) {
      final middle = (low + high) >> 1;
      if (pairs[ends[middle]].$2 < j) {
        low = middle + 1;
      } else {
        high = middle;
      }
    }
    if (low > 0) before[index] = ends[low - 1];
    low == ends.length ? ends.add(index) : ends[low] = index;
  }
  final longest = <(int, int)>[];
  for (int? at = ends.lastOrNull; at != null; at = before[at]) {
    longest.add(pairs[at]);
  }
  return longest.reversed.toList();
}

/// Shows blocks of HTML as they were typed, because the Markdown package leaves
/// them out. Comments stay hidden, as on a website.
class _HtmlAsText extends HtmlBlockSyntax {
  const _HtmlAsText();

  @override
  Node parse(BlockParser parser) {
    final html = [
      for (final line in parseChildLines(parser)) line.content,
    ].join('\n').replaceAll(RegExp(_comment), '').trim();
    if (html.isEmpty) return Text('');
    return Element('p', [
      for (final (index, line) in html.split('\n').indexed) ...[
        if (index > 0) Element.empty('br'),
        Text(line),
      ],
    ]);
  }
}

const _comment = r'<!--[\s\S]*?-->';

/// Bitbucket adds these to emoji, images and links, such as
/// `![](logo.png){: data-layout='center' }`.
const _attributes = r'\{: ?data-[^}]*\}';

/// Shows `:fingers_crossed:{: data-emoji-id='1f91e' data-emoji-text='🤞' }` as
/// 🤞. Bitbucket also writes just the code, which [EmojiSyntax] shows.
class _BitbucketEmoji extends InlineSyntax {
  _BitbucketEmoji()
    : super(r":[^\s:]+:\{:[^}]*data-emoji-text='([^'}]*)'[^}]*\}");

  @override
  bool onMatch(InlineParser parser, Match match) {
    parser.addNode(Text(match[1]!));
    return true;
  }
}

/// Leaves out something in the middle of a text.
class _Hidden extends InlineSyntax {
  _Hidden(super.pattern);

  @override
  bool onMatch(InlineParser parser, Match match) => true;
}
