import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pr_eagle/app/app.dart';
import 'package:pr_eagle/app/theme.dart';

void main() {
  testWidgets('opens on the pull request list with the design theme', (
    tester,
  ) async {
    await tester.pumpWidget(const ProviderScope(child: PrEagleApp()));
    await tester.pumpAndSettle();

    final title = find.text('Pull requests');
    expect(title, findsOneWidget);

    final theme = Theme.of(tester.element(title));
    expect(theme.colorScheme.primary, AppColors.beak);
    expect(theme.textTheme.bodyMedium?.fontFamily, AppFonts.ui);
  });
}
