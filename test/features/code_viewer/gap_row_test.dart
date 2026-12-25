import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pr_eagle/features/code_viewer/file_page.dart';
import 'package:pr_eagle/features/code_viewer/gap_row.dart';

void main() {
  Shown? asked;

  Future<void> show(WidgetTester tester, int count, {int? hidden}) =>
      tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: GapRow(
              Gap(
                index: 1,
                count: count,
                hidden: hidden ?? count,
                isFirst: false,
                isLast: false,
              ),
              shown: (top: 0, bottom: 0),
              onShow: (shown) => asked = shown,
            ),
          ),
        ),
      );

  testWidgets('opens short gaps at once and long ones in steps', (
    tester,
  ) async {
    await show(tester, 1);
    expect(find.text('Show 1 unchanged line'), findsOne);
    expect(find.text('20'), findsNothing);
    await show(tester, 40);
    expect(find.text('20'), findsNothing);
    await tester.tap(find.text('Show 40 unchanged lines'));
    expect(asked, (top: 40, bottom: 0));

    await show(tester, 41);
    await tester.tap(find.text('20').first);
    expect(asked, (top: 20, bottom: 0));
    await tester.tap(find.text('20').last);
    expect(asked, (top: 0, bottom: 20));
  });

  testWidgets('hides the lines again', (tester) async {
    await show(tester, 41, hidden: 0);
    expect(find.text('20'), findsNothing);
    await tester.tap(find.text('Hide 41 unchanged lines'));
    expect(asked, (top: 0, bottom: 0));
  });
}
