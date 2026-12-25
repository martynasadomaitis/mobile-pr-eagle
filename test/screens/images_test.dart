import 'package:flutter_test/flutter_test.dart';
import 'package:pr_eagle/app/app.dart';

import '../support/app.dart';

/// Compares screens with the images in `images/`. After an intended change, run
/// `flutter test --update-goldens test/screens/images_test.dart` and look at
/// the new images.
void main() {
  setUpAll(loadFonts);

  for (final (shape, size) in [
    ('portrait', portrait),
    ('landscape', landscape),
  ]) {
    testWidgets('screens in $shape', (tester) async {
      Future<void> expectImage(String name) => expectLater(
        find.byType(PrEagleApp),
        matchesGoldenFile('images/${name}_$shape.png'),
      );

      await openApp(tester, size: size);
      await expectImage('list');
      await tapText(tester, 'Retry failed webhooks');
      await expectImage('overview');
      await tapText(tester, 'Files 7');
      await tester.tap(find.bySemanticsLabel('Reviewed backoff.ts'));
      await tester.pumpAndSettle();
      await expectImage('files');

      await tapText(tester, 'deliver.ts');
      await expectImage('viewer');
      if (shape == 'landscape') {
        await tapText(tester, 'Unified');
        await expectImage('viewer_unified');
      }
      await tapText(tester, 'Full file');
      await tester.tap(
        shape == 'landscape'
            ? find.byTooltip('Mark reviewed')
            : find.text('Mark reviewed'),
      );
      await tester.pumpAndSettle();
      await expectImage('viewer_full');
    });
  }

  testWidgets('a narrow side and a change that lights up', (tester) async {
    Future<void> expectImage(String name) => expectLater(
      find.byType(PrEagleApp),
      matchesGoldenFile('images/$name.png'),
    );

    await openApp(tester, size: landscape);
    await tapText(tester, 'Retry failed webhooks');
    await tapText(tester, 'Files 7');
    await tapText(tester, 'deliver.ts');
    await tester.dragFrom(const Offset(415, 300), const Offset(-200, 0));
    await tester.pumpAndSettle();
    await tester.dragFrom(const Offset(150, 300), const Offset(-100, 0));
    await tester.pumpAndSettle();
    await expectImage('viewer_narrow_side');
    // The arrow also brings back the start of the lines.
    await tester.tap(find.byTooltip('Next change'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 320));
    await expectImage('viewer_next_change');
    await tester.pumpAndSettle();
  });

  testWidgets('a long Markdown description', (tester) async {
    await openApp(tester);
    await tapText(tester, 'Show VAT breakdown');
    await expectLater(
      find.byType(PrEagleApp),
      matchesGoldenFile('images/markdown.png'),
    );
  });
}
