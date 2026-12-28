import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pr_eagle/app/app.dart';

import '../support/app.dart';
import '../support/fake_bitbucket.dart';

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
      await tester.tap(find.byTooltip('Settings'));
      await tester.pumpAndSettle();
      await expectImage('settings');
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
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

  for (final (shape, size) in [
    ('portrait', portrait),
    ('landscape', landscape),
  ]) {
    testWidgets('signing in in $shape', (tester) async {
      Future<void> expectImage(String name) => expectLater(
        find.byType(PrEagleApp),
        matchesGoldenFile('images/${name}_$shape.png'),
      );

      await openBitbucket(tester, FakeBitbucket(), size: size);
      await expectImage('sign_in');
      await tapText(tester, 'GitHub');
      await expectImage('sign_in_github');
      await tapText(tester, 'Bitbucket');
      await signIn(tester);
      await tapText(tester, 'billing-web');
      await tapText(tester, 'billing-api');
      await expectImage('repositories');
      await tapText(tester, 'Follow 2');
      await tester.tap(find.byTooltip(RegExp('^Account')));
      await tester.pumpAndSettle();
      await expectImage('account');
      await tester.ensureVisible(find.text('Add an account'));
      await tapText(tester, 'Add an account');
      await expectImage('add_account');
      await signIn(
        tester,
        email: FakeBitbucket.otherEmail,
        token: FakeBitbucket.otherToken,
      );
      await tapText(tester, 'billing-api');
      await tapText(tester, 'Follow 1');
      await expectImage('list_of_second');
      await tester.tap(find.byTooltip(RegExp('^Account')));
      await tester.pumpAndSettle();
      await expectImage('accounts');
    });
  }

  for (final (shape, size) in [
    ('portrait', portrait),
    ('landscape', landscape),
  ]) {
    testWidgets('writing in $shape', (tester) async {
      Future<void> expectImage(String name) => expectLater(
        find.byType(PrEagleApp),
        matchesGoldenFile('images/${name}_$shape.png'),
      );

      await openApp(tester, size: size);
      await tapText(tester, 'Retry failed webhooks');
      await tester.tap(find.byTooltip('Edit title and description'));
      await tester.pumpAndSettle();
      await expectImage('edit');
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      await tapText(tester, 'Decline');
      await expectImage('decline');
      await tapText(tester, 'Keep it open');
      await tester.tap(find.text('Merge'));
      await tester.pumpAndSettle();
      await expectImage('merge');
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();

      await tapText(tester, 'Comments 5');
      await expectImage('comments');
      await tapText(tester, 'deliver.ts:20');
      await tapText(tester, '2 replies');
      await expectImage('thread_in_code');
      await tapText(tester, 'Reply');
      tester.view.viewInsets = FakeViewPadding(bottom: size.height * 0.4);
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'I agree with both.');
      await tester.pumpAndSettle();
      await expectImage('reply');
    });
  }

  testWidgets('a draft', (tester) async {
    await openApp(tester);
    await tapText(tester, 'Drafts 2');
    await expectLater(
      find.byType(PrEagleApp),
      matchesGoldenFile('images/list_drafts.png'),
    );
    await tapText(tester, 'Split settings page');
    await expectLater(
      find.byType(PrEagleApp),
      matchesGoldenFile('images/overview_draft.png'),
    );
  });

  testWidgets('the dark theme', (tester) async {
    Future<void> expectImage(String name) => expectLater(
      find.byType(PrEagleApp),
      matchesGoldenFile('images/dark_$name.png'),
    );

    await openApp(tester);
    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
    await tapText(tester, 'Dark');
    await expectImage('settings');
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    await expectImage('list');
    await tapText(tester, 'Retry failed webhooks');
    await expectImage('overview');
    await tester.tap(find.text('Merge'));
    await tester.pumpAndSettle();
    await expectImage('merge');
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    await tapText(tester, 'Files 7');
    await tester.tap(find.bySemanticsLabel('Reviewed backoff.ts'));
    await tester.pumpAndSettle();
    await expectImage('files');
    await tapText(tester, 'deliver.ts');
    await expectImage('viewer');
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    await tapText(tester, 'Comments 5');
    await expectImage('comments');
    await tapText(tester, 'deliver.ts:20');
    await expectImage('thread_in_code');
  });

  testWidgets('resolved comments', (tester) async {
    Future<void> expectImage(String name) => expectLater(
      find.byType(PrEagleApp),
      matchesGoldenFile('images/$name.png'),
    );

    await openApp(tester);
    await tapText(tester, 'Retry failed webhooks');
    await tapText(tester, 'Comments 5');
    for (var i = 0; i < 2; i++) {
      await tester.tap(find.byTooltip('Resolve').last);
      await tester.pumpAndSettle();
    }
    await expectImage('comments_resolved');
    await tapText(tester, 'backoff.ts:16');
    await expectImage('comments_resolved_open');
    await tapText(tester, 'Files 7');
    await tapText(tester, 'deliver.test.ts');
    await expectImage('resolved_in_code');
  });

  testWidgets('comments with wide content', (tester) async {
    await openApp(tester);
    await tapText(tester, 'Show VAT breakdown');
    await tapText(tester, 'Comments 2');
    await expectLater(
      find.byType(PrEagleApp),
      matchesGoldenFile('images/comments_wide.png'),
    );
  });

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

  testWidgets('files that are not code', (tester) async {
    Future<void> expectImage(String name) => expectLater(
      find.byType(PrEagleApp),
      matchesGoldenFile('images/$name.png'),
    );

    await openApp(tester);
    await tester.dragUntilVisible(
      find.textContaining('Rename every icon'),
      find.byType(ListView),
      const Offset(0, -200),
    );
    await tester.pumpAndSettle();
    await tapText(tester, 'Rename every icon');
    await tester.drag(find.byType(ListView), const Offset(0, -600));
    await tester.pumpAndSettle();
    await expectImage('overview_conflicts');
    await tapText(tester, 'Files');
    await expectImage('files_conflicts');
    Future<void> open(String file) async {
      await tester.enterText(find.byType(TextField), file);
      await tester.pumpAndSettle();
      await tester.tap(fileRow(file));
      await waitForImages(tester);
    }

    Future<void> back() async {
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
    }

    await open('logo.png');
    await expectImage('image_portrait');
    tester.view.physicalSize = landscape;
    await tester.pumpAndSettle();
    await expectImage('image_landscape');
    tester.view.physicalSize = portrait;
    await tester.pumpAndSettle();
    await back();

    await open('icons.woff2');
    await expectImage('binary');
    await back();

    await open('names.min.json');
    await expectImage('one_line');
    await tapText(tester, 'Wrap lines');
    await expectImage('one_line_wrapped');
    await back();

    await open('Icon.tsx');
    await tester.tap(find.text('Show theirs').first);
    await tester.pumpAndSettle();
    await expectImage('conflict_portrait');
    await tapText(tester, 'Hide');
    tester.view.physicalSize = landscape;
    await tester.pumpAndSettle();
    await expectImage('conflict_landscape');
    tester.view.physicalSize = portrait;
    await tester.pumpAndSettle();
    await back();

    await open('arrow.svg');
    await expectImage('svg_image');
    await tapText(tester, 'Diff');
    await expectImage('svg_code');
    await tester.tap(find.text('Image'));
    await waitForImages(tester);
    tester.view.physicalSize = landscape;
    await waitForImages(tester);
    await expectImage('svg_landscape');
    tester.view.physicalSize = portrait;
    await tester.pumpAndSettle();
  });

  testWidgets('a document before and after the change', (tester) async {
    Future<void> expectImage(String name) => expectLater(
      find.byType(PrEagleApp),
      matchesGoldenFile('images/$name.png'),
    );
    await openApp(tester, size: portrait);
    await tapText(tester, 'Retry failed webhooks');
    await tapText(tester, 'Files');
    await tester.tap(fileRow('webhooks.md'));
    await tester.pumpAndSettle();
    await tapText(tester, 'Preview');
    await waitForImages(tester);
    await expectImage('document_portrait');
    tester.view.physicalSize = landscape;
    await waitForImages(tester);
    await expectImage('document_landscape');
  });
}
