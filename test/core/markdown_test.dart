import 'package:flutter_test/flutter_test.dart';
import 'package:pr_eagle/core/markdown.dart';

void main() {
  String textOf(MarkdownBlock? block) => block?.node.textContent.trim() ?? '';

  /// Each pair as `old|now`, with a star when it has changed.
  List<String> compare(String old, String now) => [
    for (final pair in compareBlocks(markdownBlocks(old), markdownBlocks(now)))
      '${pair.isChanged ? '*' : ''}${textOf(pair.old)}|${textOf(pair.now)}',
  ];

  test('pairs the blocks of two versions', () {
    expect(
      compare('# A\n\none\n\ntwo\n\nend', '# A\n\nnew\n\ntwo\n\nmore\n\nend'),
      ['A|A', '*one|new', 'two|two', '*|more', 'end|end'],
    );
    expect(compare('', 'a'), ['*|a']);
    expect(compare('a', ''), ['*a|']);
    expect(compare('', ''), isEmpty);
    expect(compare('a\n\nb', 'b'), ['*a|', 'b|b']);
  });

  test('only what looks different has changed', () {
    // Lines that break elsewhere, and other signs for the same thing.
    expect(compare('one\ntwo *x*', 'one two _x_'), ['one\ntwo x|one two x']);
    expect(compare('a [b](c)', 'a [b](d)'), ['*a b|a b']);
    expect(compare('# a', '## a'), ['*a|a']);
    expect(compare('```\na  b\n```', '```\na b\n```'), ['*a  b|a b']);
  });

  test('typing the same thing in another way changes nothing', () {
    List<bool> changed(String old, String now) => [
      for (final pair in compareBlocks(
        markdownBlocks(old),
        markdownBlocks(now),
      ))
        pair.isChanged,
    ];
    // An empty line in a list, and the language of code.
    expect(changed('- a\n- b *c*', '- a\n\n- b *c*'), [false, false]);
    expect(changed('```\na\n```', '```bash\na\n```'), [false]);
    expect(changed('see `<pre>`\nx', 'see `<pre>` x'), [false]);
    // Tags show as they were typed.
    expect(changed('<b>a</b> c', '**a** c'), [true]);
    expect(changed('a <strong>b</strong>', 'a **b**'), [true]);
    expect(changed('- a\n\n  b', '- ab'), [true]);
    expect(changed('- [ ] a', '- [x] a'), [true]);
  });

  test('an image is the same when it is from the same place', () {
    List<bool> changed(String old, String now) => [
      for (final pair in compareBlocks(
        markdownBlocks(old),
        markdownBlocks(now),
        imageOf: (source, side) => source == 'x' ? side : source.toLowerCase(),
      ))
        pair.isChanged,
    ];
    expect(changed('![a](B)', '![a](b)'), [false]);
    expect(changed('- *![a](B)*', '- *![a](b)*'), [false]);
    expect(changed('![a](b)', '![a](c)'), [true]);
    expect(changed('![a](b)', '![c](b)'), [true]);
    expect(changed('![a](x)', '![a](x)'), [true]);
    // Only the images count, not the links.
    expect(changed('[a](B)', '[a](b)'), [true]);
  });

  test('images are found from the folder of the document', () {
    String? path(String source, [String document = 'docs/api/guide.md']) =>
        repositoryPath(source, document: document);
    expect(path('a.png'), 'docs/api/a.png');
    expect(path('./img/a.png'), 'docs/api/img/a.png');
    expect(path('../a.png'), 'docs/a.png');
    expect(path('../../a.png'), 'a.png');
    expect(path('/img/a.png'), 'img/a.png');
    expect(path('img/a.png', 'README.md'), 'img/a.png');
    expect(path('a%20b.png?raw=true#x'), 'docs/api/a b.png');
    expect(path('%C4%8D.png'), 'docs/api/č.png');
    expect(path('a%23b.png'), 'docs/api/a#b.png');
    for (final elsewhere in [
      '../../../a.png',
      '..%2F..%2F..%2Fa.png',
      'https://example.com/a.png',
      '//example.com/a.png',
      'data:image/png;base64,AAAA',
      '#part',
      '?raw=true',
      '',
      '/',
      'img/',
      '%FF.png',
    ]) {
      expect(path(elsewhere), isNull, reason: elsewhere);
    }
    // Nothing is left that could lead out of the repository.
    expect(path('a/..%2F..%2Fb.png'), 'docs/b.png');
  });

  test('items of a list are compared one by one', () {
    final old = markdownBlocks('4. a\n4. b');
    final now = markdownBlocks('4. a\n4. new\n4. b');
    final pairs = compareBlocks(old, now);
    expect([for (final pair in pairs) pair.isChanged], [false, true, false]);
    // Each one keeps its number.
    expect(
      [for (final block in now) block.node.attributes['start']],
      ['4', '5', '6'],
    );
    expect(compare('- a', '1. a'), ['*a|a']);
  });

  test('footnotes and references work across blocks', () {
    final blocks = markdownBlocks(
      'See [x] and[^1].\n\n[x]: http://a.b\n[^1]: Why',
    );
    expect(blocks.map(textOf).first, startsWith('See x and'));
    expect(textOf(blocks.last), startsWith('Why'));
    expect(blocks.last.isItem, isTrue);
  });

  test('settings at the start are not a heading', () {
    final [settings, title] = markdownBlocks('---\ntitle: A\n---\n# B');
    expect(settings.node.tag, 'pre');
    expect(textOf(settings), 'title: A');
    expect(textOf(title), 'B');
    expect(markdownBlocks('---\n---\n# A\n\n---').map(textOf), ['A', '']);
    // Text between two lines.
    expect(markdownBlocks('---\n\nHi: you\n\n---').map(textOf), [
      '',
      'Hi: you',
      '',
    ]);
  });

  test('reading in the background gives the same', () async {
    const text =
        '# A *b*\n\n<p>x</p>\n\n1. [c](http://d)\n\n|a|b|\n|-|-|\n|1|2|';
    final pairs = compareBlocks(
      await readInBackground(text),
      markdownBlocks(text),
    );
    expect(pairs, hasLength(4));
    expect(pairs.any((pair) => pair.isChanged), isFalse);
  });

  test('small changes in a very long document', () {
    List<MarkdownBlock> list(Map<int, String> changes) => markdownBlocks(
      [
        for (var i = 0; i < 6000; i++)
          // Some are there many times.
          '- ${changes[i] ?? (i % 10 == 0 ? 'same' : 'item $i')}',
      ].join('\n'),
    );
    final pairs = compareBlocks(
      list({}),
      list({0: 'first', 2001: 'new', 3000: 'other', 5999: 'last'}),
    );
    expect(
      [
        for (final pair in pairs)
          if (pair.isChanged) textOf(pair.now),
      ],
      ['first', 'new', 'other', 'last'],
    );
  });

  test('a paragraph with very many parts becomes plain text', () {
    final [block] = markdownBlocks('a *b* ' * 2000);
    expect(block.node.children, hasLength(1));
    expect(textOf(block), startsWith('a b a b'));
  });

  test('very different long documents are compared quickly', () {
    String text(String word) =>
        [for (var i = 0; i < 5000; i++) '$word $i'].join('\n\n');
    final pairs = compareBlocks(
      markdownBlocks(text('old')),
      markdownBlocks(text('new')),
    );
    expect(pairs, hasLength(5000));
    expect(pairs.every((pair) => pair.isChanged), isTrue);
  });
}
