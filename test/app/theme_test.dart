import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pr_eagle/app/theme.dart';
import 'package:pr_eagle/features/code_viewer/code_colors.dart';

/// How well [text] stands out from [ground], from 1 to 21. Small text needs at
/// least 4.5.
double contrast(Color text, Color ground) {
  final lights = [text.computeLuminance(), ground.computeLuminance()]..sort();
  return (lights[1] + 0.05) / (lights[0] + 0.05);
}

void main() {
  for (final (name, code) in [
    ('light', CodeColors.light),
    ('dark', CodeColors.dark),
  ]) {
    final app = code.app;
    void expectReadable(Map<String, Color> texts, Map<String, Color> grounds) {
      for (final MapEntry(key: text, value: color) in texts.entries) {
        for (final MapEntry(key: ground, value: behind) in grounds.entries) {
          expect(
            contrast(color, behind),
            greaterThanOrEqualTo(4.5),
            reason: '$text on $ground',
          );
        }
      }
    }

    test('text is readable in the $name theme', () {
      expectReadable(
        {
          'ink': app.ink,
          'mutedInk': app.mutedInk,
          'link': app.link,
          'attention': app.attention,
          'added': app.added,
          'removed': app.removed,
        },
        {
          'surface': app.surface,
          'ground': app.ground,
          'commentGround': app.commentGround,
        },
      );
      expectReadable(
        {'onBar': AppColors.onBar, 'onBarMuted': AppColors.onBarMuted},
        {'bar': app.bar, 'barRaised': app.barRaised},
      );
      expectReadable({'added': app.added}, {'its ground': app.addedGround});
      expectReadable(
        {'removed': app.removed, 'removedText': code.removedText},
        {'its ground': app.removedGround},
      );
      expectReadable(
        {'modified': app.modified},
        {'its ground': app.modifiedGround},
      );
      expectReadable({'link': app.link}, {'renamedGround': app.renamedGround});
    });

    test('code is readable in the $name theme', () {
      expectReadable(
        {
          for (final scope in [
            'keyword',
            'string',
            'number',
            'comment',
            'title',
            '',
          ])
            'code of scope "$scope"': code.forScope(scope),
        },
        {
          'surface': app.surface,
          'addedGround': app.addedGround,
          'newPart': code.newPart,
        },
      );
      expectReadable(
        {'code': app.ink},
        {
          'a line that lights up': Color.lerp(
            app.addedGround,
            AppColors.beak,
            code.flash,
          )!,
        },
      );
      expectReadable(
        {'number': code.number},
        {
          'gutter': code.gutter,
          'addedGutter': code.addedGutter,
          'removedGutter': code.removedGutter,
        },
      );
    });
  }
}
