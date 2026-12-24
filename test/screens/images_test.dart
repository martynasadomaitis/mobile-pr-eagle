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
    });
  }

  testWidgets('a long Markdown description', (tester) async {
    await openApp(tester);
    await tapText(tester, 'Show VAT breakdown');
    await expectLater(
      find.byType(PrEagleApp),
      matchesGoldenFile('images/markdown.png'),
    );
  });
}
