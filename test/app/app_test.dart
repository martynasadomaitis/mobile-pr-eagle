import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pr_eagle/app/theme.dart';

import '../support/app.dart';

void main() {
  testWidgets('opens on the pull request list with the design theme', (
    tester,
  ) async {
    await openApp(tester);

    final title = find.text('Pull requests');
    expect(title, findsOneWidget);

    final theme = Theme.of(tester.element(title));
    expect(theme.colorScheme.primary, AppColors.beak);
    expect(theme.textTheme.bodyMedium?.fontFamily, AppFonts.ui);
  });
}
