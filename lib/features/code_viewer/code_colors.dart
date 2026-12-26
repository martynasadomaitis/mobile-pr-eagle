import 'package:flutter/material.dart';

import '../../app/theme.dart';

/// Colours of the code area in the light or the dark theme. The light ones are
/// from the PR Eagle design.
class CodeColors {
  const CodeColors._({
    required this.app,
    required this.number,
    required this.gutter,
    required this.addedGutter,
    required this.removedGutter,
    required this.addedMark,
    required this.newPart,
    required this.removedMark,
    required this.track,
    required this.removedText,
    required this.selection,
    required this.flash,
    required this._keyword,
    required this._string,
    required this._value,
    required this._comment,
    required this._name,
  });

  static const light = CodeColors._(
    app: AppColors.light,
    number: Color(0xFF4F4A44),
    gutter: Color(0xFFF3F5F7),
    addedGutter: Color(0xFFC6E8D1),
    removedGutter: Color(0xFFF5CFCA),
    addedMark: Color(0xFF2E9A5C),
    newPart: Color(0xFFA3DFB8),
    removedMark: Color(0xFFD0463A),
    track: Color(0xFFE3E7EB),
    removedText: Color(0xFF665F58),
    selection: Color(0x661A73D9),
    flash: 0.6,
    keyword: Color(0xFF86246F),
    string: Color(0xFF1F6338),
    value: Color(0xFF8A4300),
    comment: Color(0xFF5F5952),
    name: Color(0xFF1A5490),
  );

  static const dark = CodeColors._(
    app: AppColors.dark,
    number: Color(0xFFB4ACA3),
    gutter: Color(0xFF23201D),
    addedGutter: Color(0xFF1F442B),
    removedGutter: Color(0xFF5A2C27),
    addedMark: Color(0xFF3DAA6A),
    newPart: Color(0xFF20502F),
    removedMark: Color(0xFFE0584B),
    track: Color(0xFF2A2623),
    removedText: Color(0xFFB8AAA3),
    selection: Color(0x733D7FD0),
    flash: 0.35,
    keyword: Color(0xFFE8A0D6),
    string: Color(0xFF93D6A4),
    value: Color(0xFFF2AE72),
    comment: Color(0xFFBDB4AB),
    name: Color(0xFF8DC0F5),
  );

  /// The colours that the code shares with the rest of the app.
  final AppColors app;
  final Color number;
  final Color gutter;
  final Color addedGutter;
  final Color removedGutter;
  final Color addedMark;

  /// Behind what is new inside an added line, on its [AppColors.addedGround].
  final Color newPart;
  final Color removedMark;
  final Color track;

  /// Removed code is grey, without syntax colours, so that added code stands
  /// out. Its red background shows that it was removed.
  final Color removedText;
  final Color selection;

  /// How much yellow a line gets when it lights up, from 0 to 1. Its text has
  /// to stay readable.
  final double flash;
  final Color _keyword;
  final Color _string;
  final Color _value;
  final Color _comment;
  final Color _name;

  /// The colour for a highlight.js scope such as `title.function`.
  Color forScope(String scope) => switch (scope.split('.').first) {
    'keyword' || 'literal' || 'selector-tag' => _keyword,
    'string' || 'regexp' || 'char' => _string,
    'number' || 'type' || 'built_in' || 'class' => _value,
    'comment' || 'quote' || 'doctag' => _comment,
    'title' || 'attr' || 'attribute' || 'name' => _name,
    'tag' || 'meta' || 'section' => _name,
    _ => app.ink,
  };
}

extension ThemeCodeColors on BuildContext {
  CodeColors get codeColors => isDark ? CodeColors.dark : CodeColors.light;
}
