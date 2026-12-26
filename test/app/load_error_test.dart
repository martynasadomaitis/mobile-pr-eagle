import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pr_eagle/app/widgets/load_error.dart';
import 'package:pr_eagle/git_providers/git_provider.dart';

void main() {
  testWidgets('only a missing connection looks like one', (tester) async {
    for (final (error, icon) in [
      (const GitException(GitFailure.offline), Icons.cloud_off),
      (const GitException(GitFailure.noPermission), Icons.lock_outline),
      (const GitException(GitFailure.notFound), Icons.search_off),
      (const FormatException('Not JSON'), Icons.error_outline),
    ]) {
      await tester.pumpWidget(
        MaterialApp(
          home: LoadError(error: error, onRetry: () {}),
        ),
      );
      expect(find.byIcon(icon), findsOne);
      expect(find.text(errorMessage(error)), findsOne);
    }
  });

  testWidgets('a broken part needs nothing around it', (tester) async {
    await tester.pumpWidget(const BrokenPart());
    expect(find.text('This part cannot be shown.'), findsOne);
    expect(tester.takeException(), isNull);
  });
}
