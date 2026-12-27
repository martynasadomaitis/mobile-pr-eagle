import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pr_eagle/features/code_viewer/steady_sliver_list.dart';

void main() {
  /// Row heights that change, by index. Rows below zero are above the centre.
  late Map<int, ValueNotifier<double>> heights;
  late ScrollController scroll;

  Future<void> open(WidgetTester tester) async {
    heights = {for (var i = -30; i < 30; i++) i: ValueNotifier(50)};
    scroll = ScrollController();
    addTearDown(scroll.dispose);
    Widget row(int index) => ValueListenableBuilder(
      valueListenable: heights[index]!,
      builder: (_, height, _) =>
          SizedBox(height: height, child: Text('$index')),
    );
    const centre = ValueKey('centre');
    await tester.pumpWidget(
      MaterialApp(
        home: CustomScrollView(
          controller: scroll,
          center: centre,
          slivers: [
            SteadySliverList(
              covered: 40,
              itemCount: 30,
              itemBuilder: (_, index) => row(-1 - index),
            ),
            SteadySliverList(
              key: centre,
              covered: 40,
              itemCount: 30,
              itemBuilder: (_, index) => row(index),
            ),
          ],
        ),
      ),
    );
  }

  double topOf(WidgetTester tester, int row) =>
      tester.getTopLeft(find.text('$row', skipOffstage: false)).dy;

  for (final (name, offset, grown, seen) in [
    ('below the centre', 500.0, 8, 12),
    ('above the centre', -1000.0, -23, -15),
  ]) {
    testWidgets('a row that grows out of sight moves nothing, $name', (
      tester,
    ) async {
      await open(tester);
      scroll.jumpTo(offset);
      await tester.pump();
      expect(topOf(tester, grown), lessThan(0));
      final before = topOf(tester, seen);
      // Also smaller again, and more than fits the screen.
      for (final height in [300.0, 20.0, 2000.0]) {
        heights[grown]!.value = height;
        await tester.pump();
        expect(topOf(tester, seen), closeTo(before, 0.01), reason: '$height');
      }
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('a row that grows in sight moves the ones below it', (
    tester,
  ) async {
    await open(tester);
    for (final (offset, above, grown, below) in [
      (500.0, 12, 14, 15),
      (-1000.0, -18, -15, -14),
    ]) {
      scroll.jumpTo(offset);
      await tester.pump();
      final before = (topOf(tester, above), topOf(tester, below));
      heights[grown]!.value = 150;
      await tester.pump();
      expect(topOf(tester, above), closeTo(before.$1, 0.01));
      expect(topOf(tester, below), closeTo(before.$2 + 100, 0.01));
    }
  });

  testWidgets('a fling goes on when a row grows', (tester) async {
    await open(tester);
    scroll.jumpTo(300);
    await tester.pump();
    await tester.fling(
      find.byType(CustomScrollView),
      const Offset(0, -100),
      1500,
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    final grown = (scroll.offset / 50).floor() - 1;
    final seen = grown + 8;
    final before = topOf(tester, seen);
    heights[grown]!.value = 400;
    await tester.pump(const Duration(milliseconds: 10));
    // A little further, and not back or far ahead.
    expect(topOf(tester, seen), inInclusiveRange(before - 40, before));
    final offset = scroll.offset;
    await tester.pumpAndSettle();
    expect(scroll.offset, greaterThan(offset));
  });
}
