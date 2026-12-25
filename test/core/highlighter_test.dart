import 'package:flutter_test/flutter_test.dart';
import 'package:pr_eagle/core/highlight/highlighter.dart';

void main() {
  test('keeps the colour of a comment that spans lines', () async {
    final lines = await highlightInBackground(
      '/* one\n   two */\nconst x = 5;',
      'typescript',
    );
    expect(lines, hasLength(3));
    expect(lines[0].single, (start: 0, end: 6, scope: 'comment'));
    expect(lines[1].single, (start: 0, end: 9, scope: 'comment'));
    expect(lines[2].first, (start: 0, end: 5, scope: 'keyword'));
  });

  test('drops colours from where the highlighter loses its place', () async {
    const code = 'b { x: y }\na[href\n] { x: y }\nc { x: y }';
    final lines = await highlightInBackground(code, 'scss');
    expect(lines, hasLength(4));
    expect(lines[0], isNotEmpty);
    expect(lines.skip(1), everyElement(isEmpty));
  });

  test('finds the language from the file name', () {
    expect(languageForPath('src/webhooks/deliver.ts'), 'typescript');
    expect(languageForPath('docker/Dockerfile'), 'dockerfile');
    expect(languageForPath('src/User.PHP'), 'php');
    expect(languageForPath('api/schema.graphql'), 'graphql');
    expect(languageForPath('icons/bin.svg'), 'xml');
    expect(languageForPath('LICENSE'), isNull);
    expect(languageForPath('data.unknown'), isNull);
  });
}
