import 'dart:ui';

import '../../app/theme.dart';

/// Colours of the code area, from the PR Eagle design.
abstract final class CodeColors {
  static const text = AppColors.ink;
  static const number = Color(0xFF4F4A44);
  static const gutter = Color(0xFFF3F5F7);
  static const addedGutter = Color(0xFFC6E8D1);
  static const removedGutter = Color(0xFFF5CFCA);
  static const addedMark = Color(0xFF2E9A5C);

  /// Behind what is new inside an added line, on its light green ground.
  static const newPart = Color(0xFFA3DFB8);
  static const removedMark = Color(0xFFD0463A);
  static const track = Color(0xFFE3E7EB);

  /// Removed code is grey, without syntax colours, so that added code stands
  /// out. Its red background shows that it was removed.
  static const removedText = Color(0xFF665F58);
  static const selection = Color(0x661A73D9);

  /// The colour for a highlight.js scope such as `title.function`.
  static Color forScope(String scope) => switch (scope.split('.').first) {
    'keyword' || 'literal' || 'selector-tag' => const Color(0xFF86246F),
    'string' || 'regexp' || 'char' => const Color(0xFF1F6338),
    'number' || 'type' || 'built_in' || 'class' => const Color(0xFF8A4300),
    'comment' || 'quote' || 'doctag' => const Color(0xFF5F5952),
    'title' || 'attr' || 'attribute' || 'name' => const Color(0xFF1A5490),
    'tag' || 'meta' || 'section' => const Color(0xFF1A5490),
    _ => text,
  };
}
