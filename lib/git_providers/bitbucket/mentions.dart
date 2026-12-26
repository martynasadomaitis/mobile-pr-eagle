/// Bitbucket writes a mention as a code, such as `@{557057:12ab}`. This shows
/// the person's name instead, and puts the code back before sending a text.
class Mentions {
  final _names = <String, String>{};
  final _codes = <String, String>{};

  /// What the shown texts were made from, to send an unchanged one as it was.
  final _originals = <String, String>{};

  static final _inHtml = RegExp(
    '<span[^>]*data-atlassian-id="([^"]+)"[^>]*>@([^<]+)</span>',
  );
  static final _inText = RegExp(r'@\{([^{}\s]+)\}');

  /// Reads who is mentioned from the same text as HTML.
  void learn(String? html) {
    for (final match in _inHtml.allMatches(html ?? '')) {
      final code = _withoutEntities(match[1]!);
      final name = _withoutEntities(match[2]!).trim();
      // Of two people with one name, the second keeps the code. Otherwise a
      // changed comment could mention the wrong one.
      if (name.isEmpty || (_codes[name] ?? code) != code) continue;
      _codes[name] = code;
      _names[code] = name;
    }
  }

  /// Keeps the codes when [toCodes] could not find them again, such as in
  /// "@Ann Lee" when Ann and Ann Lee are two people.
  String toNames(String text) {
    final named = text.replaceAllMapped(_inText, (match) {
      final name = _names[match[1]];
      return name == null ? match[0]! : '@$name';
    });
    final shown = _withCodes(named) == text ? named : text;
    if (text.contains('@')) _originals[shown] = text;
    return shown;
  }

  String toCodes(String text) => _originals[text] ?? _withCodes(text);

  String _withCodes(String text) {
    if (_codes.isEmpty) return text;
    // The longest first, so that "@Ann Lee" is not read as "@Ann".
    final names = _codes.keys.toList()
      ..sort((a, b) => b.length.compareTo(a.length));
    return text.replaceAllMapped(
      RegExp(
        '@(${names.map(RegExp.escape).join('|')})'
        r'(?![\p{L}\p{N}])',
        unicode: true,
      ),
      (match) => '@{${_codes[match[1]]}}',
    );
  }

  static String _withoutEntities(String html) => html
      .replaceAllMapped(
        RegExp('&#(x?)([0-9a-fA-F]+);'),
        (match) => String.fromCharCode(
          int.parse(match[2]!, radix: match[1]!.isEmpty ? 10 : 16),
        ),
      )
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&quot;', '"')
      .replaceAll('&amp;', '&');
}
