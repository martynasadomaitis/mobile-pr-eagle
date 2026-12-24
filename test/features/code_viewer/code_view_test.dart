import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pr_eagle/app/theme.dart';
import 'package:pr_eagle/features/code_viewer/change_track.dart';
import 'package:pr_eagle/features/code_viewer/code_colors.dart';
import 'package:pr_eagle/features/code_viewer/code_document.dart';
import 'package:pr_eagle/features/code_viewer/code_line_painter.dart';
import 'package:pr_eagle/features/code_viewer/code_selection.dart';
import 'package:pr_eagle/features/code_viewer/code_toolbar.dart';
import 'package:pr_eagle/features/code_viewer/code_view.dart';

List<CodeLine> numbered(int count) => [
  for (var i = 1; i <= count; i++) CodeLine('line $i;', number: i),
];

Finder paintedLine(int index) => find.byWidgetPredicate(
  (widget) =>
      widget is CustomPaint &&
      widget.painter is CodeLinePainter &&
      (widget.painter! as CodeLinePainter).index == index,
);

void main() {
  String? clipboard;

  Future<CodeViewState> open(
    WidgetTester tester,
    List<CodeLine> lines, {
    Map<int, Widget> insets = const {},
    void Function(int, int)? onComment,
  }) async {
    clipboard = null;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          clipboard = (call.arguments as Map)['text'] as String;
        }
        return null;
      },
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: Scaffold(
          body: CodeView(lines: lines, insets: insets, onComment: onComment),
        ),
      ),
    );
    return tester.state(find.byType(CodeView));
  }

  /// The middle of the character at a position.
  Offset at(CodeViewState view, int line, int offset) =>
      view.caretAt(CodePosition(line, offset)) + const Offset(3, -10);

  Future<(TestGesture, TestGesture)> pinchStart(
    WidgetTester tester,
    Offset centre,
    double half,
  ) async {
    final a = await tester.startGesture(centre - Offset(0, half), pointer: 11);
    final b = await tester.startGesture(centre + Offset(0, half), pointer: 12);
    await tester.pump();
    return (a, b);
  }

  testWidgets('a long press selects a word and offers to copy it', (
    tester,
  ) async {
    final view = await open(tester, [
      CodeLine('const retries = 5;', number: 1),
    ]);
    await tester.longPressAt(at(view, 0, 8));
    await tester.pumpAndSettle();
    expect(view.selection.text, 'retries');

    await tester.tap(find.text('Copy'));
    await tester.pump();
    expect(clipboard, 'retries');
    expect(view.selection.isEmpty, isTrue);
  });

  testWidgets('dragging a handle to the edge scrolls and copies every line', (
    tester,
  ) async {
    final view = await open(
      tester,
      numbered(5000),
      insets: {30: const SizedBox(height: 70, child: Text('A comment'))},
    );
    await tester.longPressAt(at(view, 2, 1));
    await tester.pumpAndSettle();
    expect(view.selection.text, 'line');

    // Take the right handle, hold it at the bottom edge, then move back up.
    final caret = view.caretAt(view.selection.end);
    final drag = await tester.startGesture(caret + const Offset(6, 12));
    await drag.moveBy(const Offset(0, 30));
    await drag.moveTo(const Offset(80, 598));
    for (var i = 0; i < 200; i++) {
      await tester.pump(const Duration(milliseconds: 50));
      if (view.selection.end.line > 230) break;
    }
    await drag.moveTo(const Offset(400, 300));
    await tester.pump();
    await drag.up();
    await tester.pumpAndSettle();

    final last = view.selection.end.line;
    expect(last, greaterThan(200));
    await tester.tap(find.text('Copy'));
    await tester.pump();
    expect(
      clipboard,
      [for (var i = 3; i <= last + 1; i++) 'line $i;'].join('\n'),
    );
  });

  testWidgets('a handle can be dragged past the other one', (tester) async {
    final view = await open(tester, numbered(20));
    await tester.longPressAt(at(view, 5, 1));
    await tester.pumpAndSettle();
    final start = view.selection.start;

    final drag = await tester.startGesture(
      view.caretAt(view.selection.end) + const Offset(6, 12),
    );
    await drag.moveBy(const Offset(0, -30));
    await drag.moveTo(at(view, 2, 0) + const Offset(3, 22));
    await tester.pump();
    await drag.up();
    await tester.pumpAndSettle();
    expect(view.selection.start.line, 2);
    expect(view.selection.end, start);
  });

  testWidgets('the menu reports which lines were selected for a comment', (
    tester,
  ) async {
    (int, int)? lines;
    final view = await open(
      tester,
      numbered(20),
      onComment: (first, last) => lines = (first, last),
    );
    await tester.longPressAt(at(view, 4, 1));
    await tester.pumpAndSettle();
    final drag = await tester.startGesture(
      view.caretAt(view.selection.end) + const Offset(6, 12),
    );
    await drag.moveBy(const Offset(0, 30));
    await drag.moveTo(at(view, 6, 2) + const Offset(3, 22));
    await tester.pump();
    await drag.up();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Comment'));
    expect(lines, (4, 6));
  });

  testWidgets('pinching keeps the code under the fingers in place', (
    tester,
  ) async {
    final view = await open(
      tester,
      [for (var i = 1; i <= 5000; i++) CodeLine('x' * 200, number: i)],
      insets: {3: const SizedBox(height: 70, child: Text('A comment'))},
    );
    await tester.drag(find.byType(CodeView), const Offset(0, -500));
    await tester.drag(find.byType(CodeView), const Offset(-300, 0));
    await tester.pumpAndSettle();

    const centre = Offset(400, 300);
    final before = view.positionAt(centre);
    final (a, b) = await pinchStart(tester, centre, 50);
    for (var half = 52.0; half <= 90; half += 2) {
      await a.moveTo(centre - Offset(0, half));
      await b.moveTo(centre + Offset(0, half));
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(view.zoom, closeTo(1.8, 0.01));
    expect(view.positionAt(centre), before);

    await a.up();
    await b.up();
    await tester.pumpAndSettle();
    expect(view.positionAt(centre), before);

    view.resetZoom();
    await tester.pumpAndSettle();
    expect(view.zoom, 1);
  });

  testWidgets('zoom stays in range and settles on 100% when close', (
    tester,
  ) async {
    final view = await open(tester, numbered(100));
    const centre = Offset(400, 300);
    var (a, b) = await pinchStart(tester, centre, 20);
    await b.moveTo(centre + const Offset(0, 280));
    await a.up();
    await b.up();
    await tester.pumpAndSettle();
    expect(view.zoom, CodeView.maxZoom);

    view.resetZoom();
    await tester.pumpAndSettle();
    (a, b) = await pinchStart(tester, centre, 100);
    await b.moveTo(centre + const Offset(0, 104));
    expect(view.zoom, closeTo(1.02, 0.001));
    await a.up();
    await b.up();
    await tester.pumpAndSettle();
    expect(view.zoom, 1);
  });

  testWidgets('one finger still scrolls after a pinch', (tester) async {
    final view = await open(tester, numbered(500));
    final (a, b) = await pinchStart(tester, const Offset(400, 300), 50);
    await a.up();
    await b.up();
    await tester.pumpAndSettle();
    await tester.drag(find.byType(CodeView), const Offset(0, -400));
    await tester.pumpAndSettle();
    expect(view.positionAt(const Offset(200, 10)).line, greaterThan(10));
  });

  testWidgets('the menu returns after scrolling and after a pinch', (
    tester,
  ) async {
    final view = await open(tester, numbered(500));
    await tester.longPressAt(at(view, 10, 1));
    await tester.pumpAndSettle();
    final scroll = await tester.startGesture(const Offset(400, 400));
    await scroll.moveBy(const Offset(0, -30));
    await scroll.moveBy(const Offset(0, -30));
    await tester.pump();
    expect(find.text('Copy'), findsNothing);
    await scroll.up();
    await tester.pumpAndSettle();
    expect(find.text('Copy'), findsOne);

    final (a, b) = await pinchStart(tester, const Offset(400, 300), 50);
    await b.moveBy(const Offset(0, 20));
    await tester.pump();
    expect(find.text('Copy'), findsNothing);
    await a.up();
    await b.up();
    await tester.pumpAndSettle();
    expect(find.text('Copy'), findsOne);

    // Not when the selected text is off screen.
    await tester.drag(find.byType(CodeView), const Offset(0, -900));
    await tester.pumpAndSettle();
    expect(find.text('Copy'), findsNothing);
  });

  testWidgets('the menu is on screen when the selection fills it', (
    tester,
  ) async {
    final view = await open(tester, numbered(500));
    view.selection.select(const CodePosition(0, 0), const CodePosition(400, 2));
    await tester.drag(find.byType(CodeView), const Offset(0, -900));
    await tester.pumpAndSettle();
    expect(tester.getRect(find.text('Copy')).bottom, lessThan(600));
  });

  testWidgets('two fingers can move the code at the zoom limit', (
    tester,
  ) async {
    final view = await open(tester, numbered(500));
    await tester.drag(find.byType(CodeView), const Offset(0, -900));
    await tester.pumpAndSettle();
    const centre = Offset(400, 300);
    final (a, b) = await pinchStart(tester, centre, 40);
    await a.moveTo(centre - const Offset(0, 140));
    await b.moveTo(centre + const Offset(0, 140));
    await tester.pump();
    expect(view.zoom, CodeView.maxZoom);

    // Where a line is really drawn, not where the scroll offset says it is.
    double drawn() => tester.getTopLeft(paintedLine(60)).dy;
    final before = drawn();
    await a.moveBy(const Offset(0, -100));
    await b.moveBy(const Offset(0, -100));
    await tester.pump();
    expect(drawn(), closeTo(before - 100, 0.5));
    await a.up();
    await b.up();
    await tester.pumpAndSettle();
  });

  testWidgets('a pinch that starts on a comment does not make it jump', (
    tester,
  ) async {
    await open(
      tester,
      numbered(500),
      insets: {30: const SizedBox(height: 300, child: Text('A comment'))},
    );
    await tester.drag(find.byType(CodeView), const Offset(0, -500));
    await tester.pumpAndSettle();
    final before = tester.getTopLeft(find.text('A comment'));
    final centre = before + const Offset(300, 200);
    final (a, b) = await pinchStart(tester, centre, 50);
    await a.moveTo(centre - const Offset(0, 55));
    await b.moveTo(centre + const Offset(0, 55));
    await tester.pump();
    expect(tester.getTopLeft(find.text('A comment')).dy, closeTo(before.dy, 1));
    await a.up();
    await b.up();
    await tester.pumpAndSettle();
  });

  testWidgets('lifting one of three fingers does not change the zoom', (
    tester,
  ) async {
    final view = await open(tester, numbered(500));
    final (a, b) = await pinchStart(tester, const Offset(400, 300), 50);
    final c = await tester.startGesture(const Offset(100, 100), pointer: 13);
    await a.up();
    await b.moveBy(const Offset(1, 1));
    await tester.pump();
    expect(view.zoom, closeTo(1, 0.05));
    await b.up();
    await c.up();
    await tester.pumpAndSettle();
  });

  testWidgets('a quick pinch keeps the selection in a short file', (
    tester,
  ) async {
    final view = await open(tester, numbered(5));
    view.selection.select(const CodePosition(1, 0), const CodePosition(3, 2));
    await tester.pump();
    final (a, b) = await pinchStart(tester, const Offset(400, 300), 50);
    await b.moveBy(const Offset(0, 60));
    await b.up();
    await a.up();
    await tester.pumpAndSettle();
    expect(view.selection.isEmpty, isFalse);
  });

  testWidgets('a long press on a comment selects no code', (tester) async {
    final view = await open(
      tester,
      numbered(20),
      insets: {3: const SizedBox(height: 90, child: Text('A comment'))},
    );
    await tester.longPress(find.text('A comment'));
    await tester.pumpAndSettle();
    expect(view.selection.isEmpty, isTrue);
  });

  testWidgets('handles and menu follow the text when the phone is turned', (
    tester,
  ) async {
    addTearDown(tester.view.reset);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(400, 800);
    final view = await open(
      tester,
      numbered(100),
      insets: {2: Text('A comment that wraps. ' * 20)},
    );
    await tester.longPressAt(at(view, 8, 1));
    await tester.pumpAndSettle();
    double gap() =>
        tester.getTopLeft(find.text('Copy')).dy -
        view.caretAt(view.selection.start).dy;
    final before = gap(), caret = view.caretAt(view.selection.start);
    tester.view.physicalSize = const Size(800, 400);
    await tester.pumpAndSettle();
    expect(view.caretAt(view.selection.start).dy, lessThan(caret.dy - 20));
    expect(gap(), closeTo(before, 1));
    // The handle can be grabbed where the text is now.
    final drag = await tester.startGesture(
      view.caretAt(view.selection.end) + const Offset(6, 12),
    );
    await drag.moveBy(const Offset(0, 40));
    await drag.moveBy(const Offset(0, 20));
    await drag.up();
    await tester.pumpAndSettle();
    expect(view.selection.end.line, greaterThan(8));
  });

  testWidgets('selected right-to-left text is highlighted', (tester) async {
    final view = await open(tester, [CodeLine('a = "אבגד";', number: 1)]);
    view.selection.select(const CodePosition(0, 5), const CodePosition(0, 9));
    await tester.pump();
    var width = 0.0;
    expect(
      paintedLine(0),
      paints..something((method, arguments) {
        if (method != #drawRect) return false;
        final paint = arguments[1] as Paint;
        if (paint.color.toARGB32() != CodeColors.selection.toARGB32()) {
          return false;
        }
        width = (arguments[0] as Rect).width;
        return true;
      }),
    );
    expect(width, greaterThan(20));
  });

  testWidgets('a long press takes the word under the finger', (tester) async {
    final view = await open(tester, [CodeLine('backoff(i) + 1', number: 1)]);
    // The right edge of the letter is closer to the gap after it.
    final end = view.caretAt(const CodePosition(0, 9));
    await tester.longPressAt(end - const Offset(1, 10));
    await tester.pumpAndSettle();
    expect(view.selection.text, 'i');
  });

  testWidgets('a long press near an edge scrolls only when moved towards it', (
    tester,
  ) async {
    final view = await open(tester, numbered(500));
    final press = await tester.startGesture(const Offset(100, 575));
    await tester.pump(const Duration(seconds: 1));
    await press.moveBy(const Offset(0, 2));
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(view.selection.start.line, view.selection.end.line);
    await press.moveBy(const Offset(0, 20));
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(view.selection.end.line, greaterThan(view.selection.start.line + 5));
    await press.up();
    await tester.pumpAndSettle();
  });

  testWidgets('a tap during a handle drag ends the drag', (tester) async {
    final view = await open(tester, numbered(500));
    await tester.longPressAt(at(view, 5, 1));
    await tester.pumpAndSettle();
    final drag = await tester.startGesture(
      view.caretAt(view.selection.end) + const Offset(6, 12),
    );
    await drag.moveBy(const Offset(0, 40));
    await drag.moveTo(const Offset(100, 598));
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tapAt(const Offset(400, 200), pointer: 21);
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump(const Duration(milliseconds: 50));
    expect(view.selection.isEmpty, isTrue);
    await drag.up();
    await tester.pumpAndSettle();

    await tester.longPressAt(const Offset(100, 300));
    await tester.pumpAndSettle();
    expect(find.text('Copy'), findsOne);
  });

  testWidgets('a line selected up to its line break is commented alone', (
    tester,
  ) async {
    (int, int)? lines;
    final view = await open(
      tester,
      numbered(500),
      onComment: (first, last) => lines = (first, last),
    );
    await tester.longPressAt(at(view, 4, 1));
    await tester.pumpAndSettle();
    view.selection.select(const CodePosition(4, 0), const CodePosition(5, 0));
    await tester.drag(find.byType(CodeView), const Offset(0, -30));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Comment'));
    expect(lines, (4, 4));
  });

  testWidgets('a mouse click clears the selection', (tester) async {
    final view = await open(tester, numbered(20));
    view.selection.select(const CodePosition(1, 0), const CodePosition(3, 2));
    await tester.pump();
    await tester.tapAt(const Offset(500, 500), kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    expect(view.selection.isEmpty, isTrue);
  });

  testWidgets('line numbers scroll away with the code', (tester) async {
    final view = await open(tester, [
      for (var i = 1; i <= 50; i++) CodeLine('x' * 300, number: i),
    ]);
    final start = view.caretAt(const CodePosition(3, 0)).dx;
    await tester.drag(find.byType(CodeView), const Offset(-250, 0));
    await tester.pumpAndSettle();
    expect(view.caretAt(const CodePosition(3, 0)).dx, lessThan(start - 200));
    // Code, not a line number, is now at the left edge.
    expect(view.positionAt(const Offset(1, 70)).offset, greaterThan(10));
  });

  testWidgets('a horizontal scrollbar shows only when lines do not fit', (
    tester,
  ) async {
    ScrollMetrics metrics() => tester
        .widget<RawScrollbar>(find.byType(RawScrollbar))
        .controller!
        .position;
    await open(tester, numbered(5));
    expect(metrics().maxScrollExtent, 0);
    await open(tester, [CodeLine('x' * 300, number: 1)]);
    await tester.pumpAndSettle();
    expect(metrics().maxScrollExtent, greaterThan(0));
    final bar = tester.widget<RawScrollbar>(find.byType(RawScrollbar));
    expect(bar.thumbVisibility, isTrue);
  });

  group('toolbar', () {
    /// Changes at lines 100 to 104, 300 (removed only) and 499 to 500.
    final lines = [
      for (var i = 1; i <= 500; i++)
        CodeLine(
          'line $i;',
          number: i,
          kind: switch (i) {
            100 || 101 || 300 => CodeLineKind.removed,
            >= 102 && <= 104 || >= 499 => CodeLineKind.added,
            _ => CodeLineKind.context,
          },
        ),
    ];

    Future<CodeViewState> openWithToolbar(WidgetTester tester) async {
      final controller = CodeViewController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(),
          home: Scaffold(
            body: Stack(
              children: [
                Positioned.fill(
                  child: CodeView(
                    lines: lines,
                    controller: controller,
                    topInset: CodeToolbar.height,
                    insets: const {102: SizedBox(height: 90)},
                  ),
                ),
                Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  child: CodeToolbar(title: 'a.ts', controller: controller),
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      return tester.state(find.byType(CodeView));
    }

    double toolbarTop(WidgetTester tester) =>
        tester.getTopLeft(find.text('a.ts')).dy;

    /// The line just below the toolbar. A change is shown two lines lower.
    int firstLine(CodeViewState view) =>
        view.positionAt(const Offset(200, CodeToolbar.height + 5)).line;

    bool enabled(WidgetTester tester, IconData icon) =>
        tester
            .widget<IconButton>(find.widgetWithIcon(IconButton, icon))
            .onPressed !=
        null;

    testWidgets('hides while scrolling down and returns on the way up', (
      tester,
    ) async {
      await openWithToolbar(tester);
      final shown = toolbarTop(tester);
      final code = find.byType(CodeView);

      await tester.drag(code, const Offset(0, -300));
      await tester.pumpAndSettle();
      expect(toolbarTop(tester), lessThan(0));

      await tester.drag(code, const Offset(0, 60));
      await tester.pumpAndSettle();
      expect(toolbarTop(tester), shown);

      await tester.drag(code, const Offset(0, -300));
      await tester.drag(code, const Offset(0, 900));
      await tester.pumpAndSettle();
      expect(toolbarTop(tester), shown);
    });

    testWidgets('stays put during a pinch', (tester) async {
      await openWithToolbar(tester);
      final shown = toolbarTop(tester);
      const centre = Offset(400, 300);
      final (a, b) = await pinchStart(tester, centre, 100);
      for (var move = 5.0; move <= 60; move += 5) {
        await a.moveTo(centre - Offset(0, 100 + move));
        await b.moveTo(centre + Offset(0, 100 + move));
        await tester.pump(const Duration(milliseconds: 16));
      }
      await a.up();
      await b.up();
      await tester.pumpAndSettle();
      expect(toolbarTop(tester), shown);
    });

    testWidgets('has a reset button only while zoomed', (tester) async {
      final view = await openWithToolbar(tester);
      final reset = find.byTooltip('Reset zoom');
      expect(reset, findsNothing);
      final (a, b) = await pinchStart(tester, const Offset(400, 300), 50);
      await b.moveBy(const Offset(0, 60));
      await a.up();
      await b.up();
      await tester.pumpAndSettle();
      expect(view.zoom, closeTo(1.6, 0.01));

      await tester.tap(reset);
      await tester.pumpAndSettle();
      expect(view.zoom, 1);
      expect(reset, findsNothing);
    });

    testWidgets('arrows go through the changes one by one', (tester) async {
      final view = await openWithToolbar(tester);
      const up = Icons.arrow_upward, down = Icons.arrow_downward;
      expect(enabled(tester, up), isFalse);

      Future<void> tap(IconData icon) async {
        await tester.tap(find.byIcon(icon));
        await tester.pumpAndSettle();
      }

      await tap(down);
      expect(firstLine(view), 99 - 2);
      expect(enabled(tester, up), isFalse);
      await tap(down);
      expect(firstLine(view), 299 - 2);
      // The last change cannot reach the top, but is on screen.
      await tap(down);
      expect(view.caretAt(const CodePosition(499, 0)).dy, lessThan(600));
      expect(enabled(tester, down), isFalse);
      await tap(up);
      expect(firstLine(view), 299 - 2);

      // After scrolling by hand, they start from what is on screen.
      await tester.drag(find.byType(CodeView), const Offset(0, 400));
      await tester.pumpAndSettle();
      await tap(down);
      expect(firstLine(view), 299 - 2);
    });

    testWidgets('arrows count from the screen after a selection scrolls', (
      tester,
    ) async {
      final view = await openWithToolbar(tester);
      await tester.tap(find.byIcon(Icons.arrow_downward));
      await tester.pumpAndSettle();
      final press = await tester.startGesture(const Offset(100, 300));
      await tester.pump(const Duration(seconds: 1));
      await press.moveTo(const Offset(100, 598));
      for (var i = 0; i < 200 && firstLine(view) < 350; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      await press.up();
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.arrow_downward));
      await tester.pumpAndSettle();
      expect(view.caretAt(const CodePosition(499, 0)).dy, lessThan(600));
    });

    testWidgets('arrows count from the screen after two fingers move it', (
      tester,
    ) async {
      final view = await openWithToolbar(tester);
      await tester.tap(find.byIcon(Icons.arrow_downward));
      await tester.pumpAndSettle();
      for (var i = 0; i < 9; i++) {
        final (a, b) = await pinchStart(tester, const Offset(400, 550), 40);
        await a.moveBy(const Offset(0, -500));
        await b.moveBy(const Offset(0, -500));
        await tester.pump();
        await a.up();
        await b.up();
        await tester.pumpAndSettle();
      }
      expect(firstLine(view), greaterThan(300));
      await tester.tap(find.byIcon(Icons.arrow_downward));
      await tester.pumpAndSettle();
      expect(view.caretAt(const CodePosition(499, 0)).dy, lessThan(600));
    });

    testWidgets('resetting the zoom still arrives at the change', (
      tester,
    ) async {
      final view = await openWithToolbar(tester);
      final (a, b) = await pinchStart(tester, const Offset(400, 300), 50);
      await b.moveBy(const Offset(0, 50));
      await a.up();
      await b.up();
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.arrow_downward));
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tap(find.byTooltip('Reset zoom'));
      await tester.pumpAndSettle();
      expect(view.zoom, 1);
      expect(firstLine(view), 99 - 2);
    });

    testWidgets('beside the change track, taps reach the code but drags seek', (
      tester,
    ) async {
      final view = await openWithToolbar(tester);
      view.selection.select(const CodePosition(1, 0), const CodePosition(3, 2));
      await tester.pump();
      const beside = Offset(800 - ChangeTrack.width - 6, 500);
      await tester.tapAt(beside);
      await tester.pumpAndSettle();
      expect(firstLine(view), 0);
      expect(view.selection.isEmpty, isTrue);
      await tester.dragFrom(beside, const Offset(0, 60));
      await tester.pumpAndSettle();
      expect(firstLine(view), greaterThan(400));
    });

    testWidgets('the menu stays hidden while the change track is dragged', (
      tester,
    ) async {
      final view = await openWithToolbar(tester);
      await tester.longPressAt(at(view, 12, 1));
      await tester.pumpAndSettle();
      expect(find.text('Copy'), findsOne);
      final drag = await tester.startGesture(const Offset(795, 45));
      await drag.moveBy(const Offset(0, 20));
      for (var i = 0; i < 5; i++) {
        await drag.moveBy(const Offset(0, 0.5));
        await tester.pump();
        await tester.pump();
        expect(find.text('Copy'), findsNothing);
      }
      await drag.up();
      await tester.pumpAndSettle();
      expect(find.text('Copy'), findsOne);
    });

    testWidgets('arrows are up to date after the phone is turned', (
      tester,
    ) async {
      addTearDown(tester.view.reset);
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(400, 12000);
      await openWithToolbar(tester);
      expect(enabled(tester, Icons.arrow_downward), isFalse);
      tester.view.physicalSize = const Size(800, 400);
      await tester.pumpAndSettle();
      expect(enabled(tester, Icons.arrow_downward), isTrue);
    });

    testWidgets('dragging the change track scrolls the file', (tester) async {
      final view = await openWithToolbar(tester);
      // The toolbar must not cover the scrollbar at the top of the file.
      expect(
        tester.getTopLeft(find.byType(ChangeTrack)).dy,
        CodeToolbar.height,
      );
      await tester.tapAt(const Offset(795, 320));
      await tester.pumpAndSettle();
      expect(view.positionAt(const Offset(200, 300)).line, closeTo(250, 10));
      final drag = await tester.startGesture(const Offset(795, 300));
      await drag.moveBy(const Offset(0, 100));
      await drag.moveTo(const Offset(795, 599));
      await tester.pump();
      await drag.up();
      await tester.pumpAndSettle();
      expect(view.caretAt(const CodePosition(499, 0)).dy, lessThan(600));
    });
  });

  testWidgets('removed lines are red and added lines green', (tester) async {
    await open(tester, [
      CodeLine('old', number: 1, kind: CodeLineKind.removed),
      CodeLine('new', number: 1, kind: CodeLineKind.added),
    ]);
    // Background, line number background and the bar at the left.
    expect(
      paintedLine(0),
      paints
        ..rect(color: AppColors.removedGround)
        ..rect(color: CodeColors.removedGutter)
        ..rect(color: CodeColors.removedMark),
    );
    expect(
      paintedLine(1),
      paints
        ..rect(color: AppColors.addedGround)
        ..rect(color: CodeColors.addedGutter)
        ..rect(color: CodeColors.addedMark),
    );
  });

  testWidgets('the track shows added and removed lines in their colours', (
    tester,
  ) async {
    await open(tester, [
      for (var i = 0; i < 100; i++)
        CodeLine(
          'x',
          number: i + 1,
          kind: i == 20
              ? CodeLineKind.removed
              : i == 21
              ? CodeLineKind.added
              : CodeLineKind.context,
        ),
    ]);
    expect(
      find.descendant(
        of: find.byType(ChangeTrack),
        matching: find.byType(CustomPaint),
      ),
      paints
        ..rect(color: CodeColors.track)
        ..rect(color: CodeColors.removedMark)
        ..rect(color: CodeColors.addedMark)
        ..rrect(),
    );
  });

  group('selection text', () {
    test('keeps tabs, non-Latin text and empty lines', () {
      final lines = [
        CodeLine('\tif (a) {'),
        CodeLine(''),
        CodeLine('\t\t// Ačiū 配信 👩‍💻'),
      ];
      final selection = CodeSelectionController(lines)
        ..select(
          CodePosition(2, lines[2].text.length),
          const CodePosition(0, 0),
        );
      expect(selection.text, '\tif (a) {\n\n\t\t// Ačiū 配信 👩‍💻');
    });

    test('shows characters that could hide or reorder code', () {
      final line = CodeLine('ok;\f\u202Erun();\t\u200Bx\r');
      expect(line.display, 'ok;\uFFFD\uFFFDrun(); \uFFFDx\r');
      for (var i = 0; i <= line.text.length; i++) {
        expect(line.toSource(line.toDisplay(i)), i);
      }
    });

    test('shows invisible characters, but leaves emoji alone', () {
      String shown(String text) => CodeLine(text).display;
      const mark = '\uFFFD';
      expect(shown('is\u200CAdmin'), 'is${mark}Admin');
      expect(shown('const \u3164 = 1'), 'const $mark = 1');
      expect(shown('x\uFE01\uFE02'), 'x$mark$mark');
      expect(shown('a\u{E0101}b'), 'a$mark${mark}b');
      for (final fine in ['👩‍💻', '❤️', '1️⃣', 'می‌خواهم', 'Ačiū']) {
        expect(shown(fine), fine);
      }
    });

    test('survives colours arriving, but not a change of text', () {
      final selection = CodeSelectionController([CodeLine('a'), CodeLine('bc')])
        ..select(const CodePosition(0, 0), const CodePosition(1, 1));
      selection.lines = [CodeLine('a', number: 1), CodeLine('bc')];
      expect(selection.text, 'a\nb');
      selection.lines = [CodeLine('a'), CodeLine('xx')];
      expect(selection.isEmpty, isTrue);
    });

    test('maps tabs to columns and back', () {
      final line = CodeLine('\tab\tc');
      expect(line.display, '    ab  c');
      expect(line.toDisplay(1), 4);
      expect(line.toDisplay(4), 8);
      for (var i = 0; i <= line.text.length; i++) {
        expect(line.toSource(line.toDisplay(i)), i);
      }
    });
  });
}
