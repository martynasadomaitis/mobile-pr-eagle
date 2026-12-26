import 'package:flutter_test/flutter_test.dart';
import 'package:pr_eagle/core/line_changes.dart';

void main() {
  /// The added lines, with brackets around what is new inside them.
  List<String> compare(List<String> removed, List<String> added) {
    final change = Replacement(removed, added);
    final parts = [for (var i = 0; i < added.length; i++) change.newPartsOf(i)];
    return [
      for (final (i, line) in added.indexed)
        [
          for (final (n, (:start, :end)) in parts[i].indexed) ...[
            line.substring(n == 0 ? 0 : parts[i][n - 1].end, start),
            '[${line.substring(start, end)}]',
          ],
          line.substring(parts[i].isEmpty ? 0 : parts[i].last.end),
        ].join(),
    ];
  }

  String one(String removed, String added) =>
      compare([removed], [added]).single;

  test('marks what is new inside a line', () {
    expect(one('retries = 3;', 'retries = 5;'), 'retries = [5];');
    expect(
      one(
        "import { post } from './http';",
        "import { post, get } from './http';",
      ),
      "import { post[, get] } from './http';",
    );
    expect(
      one('  final maxRetryCount = 1;', '  final maxRetryLimit = 1;'),
      '  final maxRetry[Limit] = 1;',
    );
    expect(one('send(webhook);', 'send(webhooks);'), 'send(webhook[s]);');
    expect(one('  return a;', '    return a;'), '  [  ]return a;');
    expect(one('f(a, b, true)', 'f(c, d, true)'), 'f([c], [d], true)');
    expect(
      one('the old name was here', 'the brand new name was here'),
      'the [brand new] name was here',
    );
  });

  test('marks nothing when nothing is new, or all of it is', () {
    expect(one('send(webhooks);', 'send(webhook);'), 'send(webhook);');
    expect(one('f(a, b)', 'f(a)'), 'f(a)');
    expect(one('same', 'same'), 'same');
    expect(one('return null;', 'await saveAttempt(id);'), isNot(contains('[')));
    expect(one('', 'text'), 'text');
    expect(one('text', ''), '');
  });

  test('finds the line that was replaced', () {
    expect(
      compare(
        ['final a = first(1);', 'final b = second(2);'],
        [
          '// Explains both.',
          'final a = first(3);',
          '',
          'final b = second(4);',
        ],
      ),
      [
        '// Explains both.',
        'final a = first([3]);',
        '',
        'final b = second([4]);',
      ],
    );
  });

  test('compares very large changes line by line', () {
    String line(int i, String name) => 'call$i($name, with, some, words);';
    final marked = compare(
      [for (var i = 0; i < 400; i++) line(i, 'old')],
      [for (var i = 0; i < 401; i++) line(i, 'fresh')],
    );
    expect(marked[399], 'call399([fresh], with, some, words);');
    expect(marked[400], line(400, 'fresh'));
  });

  test('never cuts through an emoji', () {
    // These two share their first half.
    expect(one('mood = "😀";', 'mood = "😀😁";'), 'mood = "😀[😁]";');
    expect(one('mood = "😀";', 'mood = "😁";'), 'mood = "[😁]";');
    expect(one('mood = "😀";', 'mood = "😁😀";'), 'mood = "[😁]😀";');
  });

  test('very long lines show everything between their differences', () {
    final same = 'const a = 1; ' * 10000;
    List<String> partsOf(String old, String now) => [
      for (final (:start, :end) in Replacement([old], [now]).newPartsOf(0))
        now.substring(start, end),
    ];
    expect(partsOf('$same one $same', '$same two $same'), ['two']);
    expect(partsOf('$same😀$same', '$same😁$same'), ['😁']);
    // Only lost something, and nothing in common.
    expect(partsOf('$same one $same', '$same$same'), isEmpty);
    expect(partsOf('short', same), isEmpty);
  });
}
