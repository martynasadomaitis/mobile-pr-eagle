import 'package:flutter/foundation.dart';
import 'package:re_highlight/re_highlight.dart';

import 'languages.dart';

/// A highlighted part of one line, with the highlight.js scope that applies.
typedef HighlightToken = ({int start, int end, String scope});

/// Highlights a whole file in the background and returns tokens per line.
///
/// The whole file is needed because comments and strings can span lines.
Future<List<List<HighlightToken>>> highlightInBackground(
  String code,
  String language,
) => compute((input) => highlight(input.$1, input.$2), (
  code,
  language,
), debugLabel: 'highlight');

/// The highlight.js language for a file, or null to show plain text.
String? languageForPath(String path) {
  final name = path.split('/').last.toLowerCase();
  if (name == 'dockerfile') return 'dockerfile';
  if (name == 'makefile') return 'makefile';
  final extension = name.contains('.') ? name.split('.').last : '';
  return _languages[extension];
}

const _languages = {
  'bash': 'bash',
  'c': 'c',
  'cc': 'cpp',
  'cjs': 'javascript',
  'cpp': 'cpp',
  'cs': 'csharp',
  'css': 'css',
  'cts': 'typescript',
  'cxx': 'cpp',
  'dart': 'dart',
  'go': 'go',
  'gql': 'graphql',
  'gradle': 'gradle',
  'graphql': 'graphql',
  'h': 'cpp',
  'hh': 'cpp',
  'hpp': 'cpp',
  'htm': 'xml',
  'html': 'xml',
  'ini': 'ini',
  'java': 'java',
  'js': 'javascript',
  'json': 'json',
  'jsx': 'javascript',
  'kt': 'kotlin',
  'kts': 'kotlin',
  'less': 'less',
  'lua': 'lua',
  'md': 'markdown',
  'mjs': 'javascript',
  'mts': 'typescript',
  'php': 'php',
  'pl': 'perl',
  'py': 'python',
  'rb': 'ruby',
  'rs': 'rust',
  'scala': 'scala',
  'scss': 'scss',
  'sh': 'bash',
  'sql': 'sql',
  'svg': 'xml',
  'swift': 'swift',
  'toml': 'ini',
  'ts': 'typescript',
  'tsx': 'typescript',
  'twig': 'twig',
  'vue': 'xml',
  'xml': 'xml',
  'yaml': 'yaml',
  'yml': 'yaml',
};

/// The same as [highlightInBackground], but without a background.
@visibleForTesting
List<List<HighlightToken>> highlight(String code, String language) {
  final highlighter = Highlight()..registerLanguages(highlightLanguages);
  final renderer = _LineRenderer();
  highlighter.highlight(code: code, language: language).render(renderer);
  // re_highlight can drop a line break, or stop early at an error inside a
  // grammar. From that line on, colours would not match the text.
  final rendered = renderer.text.toString();
  if (rendered == code) return renderer.lines;
  var same = 0;
  while (same < rendered.length &&
      same < code.length &&
      rendered.codeUnitAt(same) == code.codeUnitAt(same)) {
    same++;
  }
  final good = '\n'.allMatches(code.substring(0, same)).length;
  final lineCount = '\n'.allMatches(code).length + 1;
  return [
    ...renderer.lines.take(good),
    for (var i = good; i < lineCount; i++) [],
  ];
}

class _LineRenderer implements HighlightRenderer {
  final List<List<HighlightToken>> lines = [[]];
  final text = StringBuffer();
  final List<String?> _scopes = [];
  int _column = 0;

  @override
  void openNode(DataNode node) => _scopes.add(node.scope);

  @override
  void closeNode(DataNode node) => _scopes.removeLast();

  @override
  void addText(String text) {
    this.text.write(text);
    final scope = _scopes.lastWhere((s) => s != null, orElse: () => null);
    final parts = text.split('\n');
    for (var i = 0; i < parts.length; i++) {
      if (i > 0) {
        lines.add([]);
        _column = 0;
      }
      final end = _column + parts[i].length;
      if (scope != null && end > _column) {
        lines.last.add((start: _column, end: end, scope: scope));
      }
      _column = end;
    }
  }
}
