import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pr_eagle/app/theme.dart';
import 'package:pr_eagle/app/widgets/toolbar.dart';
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
      widget.painter is CodeRowPainter &&
      (widget.painter! as CodeRowPainter).index == index,
);

void main() {
  String? clipboard;

  Future<CodeViewState> open(
    WidgetTester tester,
    List<CodeLine> lines, {
    Map<int, Widget> insets = const {},
    void Function(int, int, int)? onComment,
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

  testWidgets('the toolbar makes a long file name smaller, up to a point', (
    tester,
  ) async {
    Future<(double, bool)> titleOf(String title) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 300,
              child: CodeToolbar(
                title: title,
                controller: CodeViewController(),
              ),
            ),
          ),
        ),
      );
      final text = tester.renderObject<RenderParagraph>(
        find.descendant(of: find.text(title), matching: find.byType(RichText)),
      );
      return (text.text.style!.fontSize!, text.didExceedMaxLines);
    }

    // Letters are as wide as the text size here, and there is room for 204.
    expect(await titleOf('main.dart'), (15, false));
    final (size, isCut) = await titleOf('sixteen_long.dart');
    expect(size, inExclusiveRange(11, 15));
    expect(isCut, isFalse);
    expect(await titleOf('a_much_longer_name_of_a_file.dart'), (11, true));
  });

  testWidgets('a smaller file name is not cut off when it could fit', (
    tester,
  ) async {
    const title = 'deliver_webhook.test.ts';
    for (final isBold in [false, true]) {
      final sizes = <double>{};
      for (var width = 340.0; width < 470; width += 3) {
        await tester.pumpWidget(
          MaterialApp(
            theme: buildTheme(),
            home: MediaQuery(
              data: MediaQueryData(boldText: isBold),
              child: Align(
                child: SizedBox(
                  width: width,
                  child: CodeToolbar(
                    title: title,
                    controller: CodeViewController(),
                  ),
                ),
              ),
            ),
          ),
        );
        final text = tester.renderObject<RenderParagraph>(
          find.descendant(
            of: find.text(title),
            matching: find.byType(RichText),
          ),
        );
        final size = text.text.style!.fontSize!;
        sizes.add(size);
        if (size > 11) {
          expect(text.didExceedMaxLines, isFalse, reason: '$width $isBold');
        }
      }
      expect(sizes, hasLength(9));
    }
  });

  testWidgets('what is new inside an added line has a stronger colour', (
    tester,
  ) async {
    CodeLine line(LineKind kind) => CodeLine(
      '\ta = 5;',
      number: 1,
      kind: kind,
      findNewParts: () => [(start: 5, end: 6)],
    );
    await open(tester, [line(LineKind.added), line(LineKind.context)]);
    await tester.pumpAndSettle();
    final view = tester.getRect(find.byType(CodeView));
    final row = tester.getRect(paintedLine(0));
    final painter =
        tester.widget<CustomPaint>(paintedLine(0)).painter! as CodeRowPainter;
    final metrics = painter.cache.metrics;
    // Near the top left corner of a character, where no letter is drawn.
    Offset at(int column, {int line = 0}) =>
        row.topLeft +
        Offset(metrics.gutterWidth + column * metrics.charWidth, 0) +
        Offset(1, 1 + line * row.height);
    final image = await tester.runAsync(
      () => captureImage(tester.element(find.byType(CodeView))),
    );
    final pixels = await tester.runAsync(() => image!.toByteData());
    final width = image!.width;
    image.dispose();
    Color colorAt(Offset place) {
      final at = place - view.topLeft;
      final rgba = pixels!.getUint32(
        (at.dy.floor() * width + at.dx.floor()) * 4,
      );
      return Color((rgba & 0xFF) << 24 | rgba >> 8);
    }

    // The tab takes four columns, so the 5 is in the ninth.
    expect(colorAt(at(8)), CodeColors.light.newPart);
    expect(colorAt(at(7)), AppColors.light.addedGround);
    expect(colorAt(at(9)), AppColors.light.addedGround);
    expect(colorAt(at(8, line: 1)), AppColors.light.surface);
  });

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
      onComment: (_, first, last) => lines = (first, last),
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
        if (paint.color.toARGB32() != CodeColors.light.selection.toARGB32()) {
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
      onComment: (_, first, last) => lines = (first, last),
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
            100 || 101 || 300 => LineKind.removed,
            >= 102 && <= 104 || >= 499 => LineKind.added,
            _ => LineKind.context,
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
                    topInset: Toolbar.rowHeight,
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
        view.positionAt(const Offset(200, Toolbar.rowHeight + 5)).line;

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

      // A finger that moves back and forth a little changes nothing.
      for (final by in [60.0, -60.0, 60.0, -60.0]) {
        await tester.drag(code, Offset(0, by));
        await tester.pumpAndSettle();
        expect(toolbarTop(tester), lessThan(0));
      }
      await tester.drag(code, const Offset(0, 120));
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

    testWidgets('the change that an arrow leads to lights up for a moment', (
      tester,
    ) async {
      await openWithToolbar(tester);
      double? light(int row) {
        final paint = tester.widget<CustomPaint>(paintedLine(row));
        return (paint.painter! as CodeRowPainter).flash?.value;
      }

      await tester.tap(find.byTooltip('Next change'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      // It covers the whole change, and only that.
      expect(light(98), isNull);
      expect(light(99), 1);
      expect(light(103), 1);
      expect(light(104), isNull);
      await tester.pump(const Duration(milliseconds: 300));
      expect(light(99), inExclusiveRange(0, 1));
      await tester.pumpAndSettle();
      expect(light(99), 0);

      await tester.tap(find.byTooltip('Next change'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(light(299), 1);
      await tester.pumpAndSettle();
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
      expect(tester.getTopLeft(find.byType(ChangeTrack)).dy, Toolbar.rowHeight);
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

  testWidgets('a long press on a tab selects the space, not the word', (
    tester,
  ) async {
    final view = await open(tester, [CodeLine('\treturn;', number: 1)]);
    final word = view.caretAt(const CodePosition(0, 1));
    await tester.longPressAt(word + const Offset(-4, -10));
    await tester.pumpAndSettle();
    expect(view.selection.text, '\t');
  });

  testWidgets('a comment for a line that is not there comes last', (
    tester,
  ) async {
    await open(
      tester,
      numbered(3),
      insets: const {2: Text('on 3'), 9: Text('on 10'), -5: Text('above')},
    );
    expect(tester.takeException(), isNull);
    final [above, on3, on10] = [
      for (final text in ['above', 'on 3', 'on 10'])
        tester.getTopLeft(find.text(text)).dy,
    ];
    expect(above, 0);
    expect(on3, greaterThan(above));
    expect(on10, greaterThan(on3));
  });

  testWidgets('the track moves its marks when a comment grows', (tester) async {
    final height = ValueNotifier(20.0);
    addTearDown(height.dispose);
    await open(
      tester,
      [...numbered(3), CodeLine('new', number: 4, kind: LineKind.added)],
      insets: {
        0: ValueListenableBuilder(
          valueListenable: height,
          builder: (_, height, _) => SizedBox(height: height),
        ),
      },
    );
    await tester.pumpAndSettle();
    final track = tester.renderObject(
      find.descendant(
        of: find.byType(ChangeTrack),
        matching: find.byType(CustomPaint),
      ),
    );
    expect(track.debugNeedsPaint, isFalse);
    height.value = 120;
    await tester.pump();
    // Its new height is known after this frame, so the track is drawn again.
    expect(tester.binding.hasScheduledFrame, isTrue);
    expect(track.debugNeedsPaint, isTrue);
  });

  group('side by side', () {
    final long = 'const text = ${'word ' * 30};';
    final old = [CodeLine('a', number: 1), CodeLine('old', number: 2), null];
    final now = [
      CodeLine('a', number: 1),
      CodeLine(long, number: 2, kind: LineKind.added),
      CodeLine('last', number: 3, kind: LineKind.added),
    ];

    Future<CodeViewState> openBoth(
      WidgetTester tester,
      List<CodeLine?> old,
      List<CodeLine?> now,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(),
          home: Scaffold(
            body: CodeView(lines: now, oldLines: old),
          ),
        ),
      );
      return tester.state(find.byType(CodeView));
    }

    testWidgets('long lines wrap, and never scroll sideways', (tester) async {
      await openBoth(tester, old, now);
      final [first, second, third] = [
        for (var i = 0; i < 3; i++) tester.getSize(paintedLine(i)).height,
      ];
      expect(second, greaterThanOrEqualTo(3 * first));
      expect(second % first, 0);
      expect(third, first);
      expect(tester.getSize(paintedLine(1)).width, 800 - ChangeTrack.width);
    });

    testWidgets('a selection stays on the side where it starts', (
      tester,
    ) async {
      final view = await openBoth(tester, old, now);
      final press = await tester.startGesture(const Offset(60, 10));
      await tester.pump(const Duration(milliseconds: 700));
      // Towards the last row, over the other side.
      await press.moveTo(const Offset(700, 30));
      await tester.pump();
      await press.up();
      await tester.pumpAndSettle();
      expect(view.selection.column, 0);
      expect(view.selection.text, 'a\nold');

      await tester.longPressAt(const Offset(450, 10));
      await tester.pumpAndSettle();
      expect(view.selection.column, 1);
      expect(view.selection.text, 'a');
    });

    testWidgets('a selection can cover the parts of a wrapped line', (
      tester,
    ) async {
      final view = await openBoth(tester, old, now);
      final row = tester.getRect(paintedLine(1));
      await tester.longPressAt(Offset(460, row.bottom - 10));
      await tester.pumpAndSettle();
      expect(view.selection.text, 'word');
      final start = view.caretAt(view.selection.start);
      final end = view.caretAt(view.selection.end, atEnd: true);
      expect(start.dy, closeTo(row.bottom, 0.1));
      expect(end.dy, start.dy);
      expect(end.dx, greaterThan(start.dx));
    });

    testWidgets('the separator gives one side more room', (tester) async {
      final many = [
        for (var i = 1; i <= 300; i++) CodeLine('$i $long', number: i),
      ];
      final chosen = <double>[];
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(),
          home: Scaffold(
            body: CodeView(lines: many, oldLines: many, onSplit: chosen.add),
          ),
        ),
      );
      final view = tester.state<CodeViewState>(find.byType(CodeView));
      const middle = (800 - ChangeTrack.width) / 2;
      // It lies over the code, which still scrolls.
      await tester.dragFrom(const Offset(middle, 400), const Offset(0, -300));
      await tester.pumpAndSettle();
      final first = view.positionAt(const Offset(60, 1)).line;
      expect(first, greaterThan(0));
      final height = tester.getSize(paintedLine(first + 1)).height;
      expect(chosen, isEmpty);

      await tester.dragFrom(const Offset(middle, 300), const Offset(-250, 0));
      await tester.pumpAndSettle();
      final share = (middle - 250) / (middle * 2);
      expect(chosen.single, closeTo(share, 0.01));
      expect(view.positionAt(const Offset(60, 1)).line, first);
      // The wide side decides where lines wrap, also for the narrow one.
      expect(tester.getSize(paintedLine(first + 1)).height, lessThan(height));

      // Each side is where the separator says.
      await tester.longPressAt(const Offset(middle - 100, 300));
      await tester.pumpAndSettle();
      expect(view.selection.column, 1);
      await tester.longPressAt(const Offset(100, 300));
      await tester.pumpAndSettle();
      expect(view.selection.column, 0);

      // It stays on screen, and settles in the middle when close to it.
      await tester.dragFrom(
        const Offset(middle - 250, 200),
        const Offset(-300, 0),
      );
      await tester.pumpAndSettle();
      expect(chosen.last, CodeView.minSplit);
      final at = chosen.last * middle * 2;
      await tester.dragFrom(Offset(at, 200), Offset(middle - at + 8, 0));
      await tester.pumpAndSettle();
      expect(chosen.last, 0.5);
      expect(tester.getSize(paintedLine(first + 1)).height, height);
    });

    testWidgets('the separator lets other touches through', (tester) async {
      final many = [
        for (var i = 1; i <= 300; i++) CodeLine('$i $long', number: i),
      ];
      final chosen = <double>[];
      Widget build({Widget? instead}) => MaterialApp(
        theme: buildTheme(),
        home: Scaffold(
          body:
              instead ??
              CodeView(lines: many, oldLines: many, onSplit: chosen.add),
        ),
      );
      await tester.pumpWidget(build());
      final view = tester.state<CodeViewState>(find.byType(CodeView));
      const line = Offset((800 - ChangeTrack.width) / 2, 300);
      await tester.dragFrom(line, const Offset(0, -300));
      await tester.pumpAndSettle();
      expect(view.positionAt(const Offset(60, 1)).line, greaterThan(0));

      final a = await tester.startGesture(line, pointer: 11);
      final b = await tester.startGesture(
        line + const Offset(0, 100),
        pointer: 12,
      );
      await b.moveBy(const Offset(0, 60));
      await a.up();
      await b.up();
      await tester.pumpAndSettle();
      expect(view.zoom, closeTo(1.6, 0.1));
      expect(chosen, isEmpty);
      view.resetZoom();
      await tester.pumpAndSettle();

      // Turning the phone replaces the view while a finger is down.
      final drag = await tester.startGesture(line);
      await drag.moveBy(const Offset(-20, 0));
      await drag.moveBy(const Offset(-80, 0));
      await tester.pump();
      await tester.pumpWidget(build(instead: const SizedBox()));
      await drag.up();
      expect(chosen.single, closeTo(0.37, 0.03));
    });

    testWidgets('a narrow side scrolls sideways on its own', (tester) async {
      final chosen = <double>[];
      final wide = [CodeLine('start ${'middle ' * 3}finish', number: 1)];
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(),
          home: Scaffold(
            body: CodeView(lines: wide, oldLines: wide, onSplit: chosen.add),
          ),
        ),
      );
      final view = tester.state<CodeViewState>(find.byType(CodeView));
      double textAt(int column) {
        view.selection.select(
          const CodePosition(0, 0),
          const CodePosition(0, 1),
          column: column,
        );
        return view.caretAt(view.selection.start).dx;
      }

      // Everything fits, so nothing scrolls.
      const middle = (800 - ChangeTrack.width) / 2;
      final fitting = (textAt(0), textAt(1));
      await tester.dragFrom(const Offset(200, 200), const Offset(-150, 0));
      await tester.dragFrom(const Offset(600, 200), const Offset(-150, 0));
      await tester.pumpAndSettle();
      expect((textAt(0), textAt(1)), fitting);

      // To a quarter for the old side.
      await tester.dragFrom(const Offset(middle, 200), const Offset(-196, 0));
      await tester.pumpAndSettle();
      final split = chosen.single * middle * 2;
      final now = textAt(1);
      await tester.dragFrom(const Offset(150, 200), const Offset(-100, 0));
      await tester.pumpAndSettle();
      expect(textAt(0), lessThan(fitting.$1 - 60));
      expect(textAt(1), now);
      await tester.fling(
        find.byType(CodeView),
        const Offset(-300, 0),
        2000,
        warnIfMissed: false,
      );
      await tester.pumpAndSettle();
      // The wide side has nothing more to show.
      expect(textAt(1), now);

      // To its end, where the last word is.
      for (var i = 0; i < 5; i++) {
        await tester.dragFrom(const Offset(140, 200), const Offset(-120, 0));
      }
      await tester.pumpAndSettle();
      await tester.longPressAt(Offset(split - 45, 10));
      await tester.pumpAndSettle();
      expect((view.selection.column, view.selection.text), (0, 'finish'));
      final end = view.caretAt(view.selection.end, atEnd: true).dx;
      expect(end, lessThan(split));

      // The menu does not stop the code from scrolling back.
      for (var i = 0; i < 5; i++) {
        await tester.dragFrom(const Offset(40, 300), const Offset(130, 0));
      }
      await tester.pumpAndSettle();
      expect(textAt(0), fitting.$1);

      // Selecting towards the separator brings the rest into view.
      final press = await tester.startGesture(const Offset(80, 10));
      await tester.pump(const Duration(milliseconds: 700));
      await press.moveTo(Offset(split - 5, 10));
      for (var i = 0; i < 30; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(view.selection.text, endsWith('finish'));
      await press.up();
      await tester.pumpAndSettle();
      expect(textAt(0), lessThan(0));
    });

    testWidgets('both sides scroll the code, and buttons can be tapped', (
      tester,
    ) async {
      final many = [
        for (var i = 1; i <= 300; i++) CodeLine('$i $long', number: i),
      ];
      var taps = 0;
      for (final split in [0.5, 0.3]) {
        await tester.pumpWidget(
          MaterialApp(
            theme: buildTheme(),
            home: Scaffold(
              body: CodeView(
                key: ValueKey(split),
                lines: many,
                oldLines: many,
                split: split,
                insets: {
                  -1: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      for (final name in ['left', 'right'])
                        TextButton(onPressed: () => taps++, child: Text(name)),
                    ],
                  ),
                },
              ),
            ),
          ),
        );
        taps = 0;
        await tester.tap(find.text('left'));
        await tester.tap(find.text('right'));
        expect(taps, 2);
        final view = tester.state<CodeViewState>(find.byType(CodeView));
        var last = view.positionAt(const Offset(60, 100)).line;
        for (final x in [100.0, 600.0]) {
          await tester.dragFrom(Offset(x, 500), const Offset(0, -300));
          await tester.pumpAndSettle();
          final line = view.positionAt(const Offset(60, 100)).line;
          expect(line, greaterThan(last));
          last = line;
        }
      }
    });

    testWidgets('zooming a narrow side keeps the code under the fingers', (
      tester,
    ) async {
      final many = [
        for (var i = 1; i <= 300; i++) CodeLine('$i $long', number: i),
      ];
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(),
          home: Scaffold(
            body: CodeView(lines: many, oldLines: many, split: 0.3),
          ),
        ),
      );
      final view = tester.state<CodeViewState>(find.byType(CodeView));
      await tester.dragFrom(const Offset(200, 300), const Offset(-120, 0));
      await tester.pumpAndSettle();
      const centre = Offset(120, 300);
      await tester.longPressAt(centre);
      await tester.pumpAndSettle();
      final before = view.positionAt(centre);
      expect(view.selection.column, 0);
      final (a, b) = await pinchStart(tester, centre, 100);
      await a.moveTo(centre - const Offset(0, 130));
      await b.moveTo(centre + const Offset(0, 130));
      await tester.pump();
      expect(view.zoom, closeTo(1.3, 0.05));
      expect(view.positionAt(centre), before);
      await a.up();
      await b.up();
      await tester.pumpAndSettle();
      view.resetZoom();
      await tester.pumpAndSettle();

      // Zooming on the other side keeps what is at the left edge of this one.
      const edge = Offset(5, 300);
      double shift() => view.caretAt(view.selection.start).dx / view.zoom;
      final shiftBefore = shift();
      expect(view.positionAt(edge).line, greaterThan(0));
      final (c, d) = await pinchStart(tester, const Offset(500, 300), 100);
      await c.moveTo(const Offset(500, 170));
      await d.moveTo(const Offset(500, 430));
      await tester.pump();
      expect(view.zoom, closeTo(1.3, 0.05));
      expect(shift(), closeTo(shiftBefore, 1));
      await c.up();
      await d.up();
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    testWidgets('handles do not show over the other side', (tester) async {
      Future<void> show(double split) => tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(),
          home: Scaffold(
            body: CodeView(lines: now, oldLines: now, split: split),
          ),
        ),
      );
      await show(0.5);
      final view = tester.state<CodeViewState>(find.byType(CodeView));
      await tester.longPressAt(const Offset(250, 30));
      await tester.pumpAndSettle();
      expect(view.selection.text, 'word');
      Iterable<double> shown() => tester
          .widgetList<Opacity>(
            find.descendant(
              of: find.byType(CodeView),
              matching: find.byType(Opacity),
            ),
          )
          .map((handle) => handle.opacity);
      expect(shown(), [1, 1]);
      await show(0.2);
      await tester.pumpAndSettle();
      expect(shown(), [0, 0]);
    });

    testWidgets('zooming wraps lines again and keeps the place', (
      tester,
    ) async {
      final many = [
        for (var i = 1; i <= 300; i++) CodeLine('$i $long', number: i),
      ];
      final view = await openBoth(tester, many, many);
      await tester.drag(find.byType(CodeView), const Offset(0, -2000));
      await tester.pumpAndSettle();
      const centre = Offset(400, 300);
      final before = view.positionAt(centre).line;
      final heightBefore = tester.getSize(paintedLine(before)).height;
      final (a, b) = await pinchStart(tester, centre, 100);
      await a.moveTo(centre - const Offset(0, 160));
      await b.moveTo(centre + const Offset(0, 160));
      await tester.pump();
      expect(view.positionAt(centre).line, before);
      expect(
        tester.getSize(paintedLine(before)).height,
        greaterThan(heightBefore * 1.6),
      );
      await a.up();
      await b.up();
      await tester.pumpAndSettle();
    });
  });

  testWidgets('a new view of the same file starts at the same place', (
    tester,
  ) async {
    final controller = CodeViewController();
    addTearDown(controller.dispose);
    Future<CodeViewState> show(Widget view) async {
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: view)));
      await tester.pump();
      return tester.state(find.byType(CodeView));
    }

    final all = numbered(500);
    var view = await show(
      CodeView(key: const Key('full'), lines: all, controller: controller),
    );
    await tester.drag(find.byType(CodeView), const Offset(0, -4000));
    await tester.pumpAndSettle();
    final top = view.positionAt(Offset.zero).line + 1;
    expect(top, greaterThan(100));

    // Only every third line, with a widget of a height that is not known.
    final some = [
      for (final line in all)
        if (line.number! % 3 == 0) line,
    ];
    view = await show(
      CodeView(
        key: const Key('some'),
        lines: some,
        insets: const {4: SizedBox(height: 90)},
        controller: controller,
      ),
    );
    final shown = some[view.positionAt(Offset.zero).line].number!;
    expect(shown - top, inInclusiveRange(0, 2));

    // Adding lines above moves nothing.
    view = await show(
      CodeView(key: const Key('some'), lines: all, controller: controller),
    );
    expect(view.positionAt(Offset.zero).line + 1, shown);
  });

  group('keeps its place', () {
    const bar = 80.0;

    Future<CodeViewState> show(
      WidgetTester tester,
      List<CodeLine?> lines, {
      List<CodeLine?>? oldLines,
      CodeViewController? controller,
      double topInset = bar,
      double textScale = 1,
      Map<int, Widget> insets = const {},
      Key? key,
    }) async {
      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery.withClampedTextScaling(
            minScaleFactor: textScale,
            maxScaleFactor: textScale,
            child: Scaffold(
              body: CodeView(
                key: key,
                lines: lines,
                oldLines: oldLines,
                insets: insets,
                controller: controller,
                topInset: topInset,
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      return tester.state(find.byType(CodeView));
    }

    CodeViewController newController() {
      final controller = CodeViewController();
      addTearDown(controller.dispose);
      return controller;
    }

    String topLine(
      CodeViewState view,
      List<CodeLine?> lines, {
      double inset = bar,
    }) => lines[view.positionAt(Offset(60, inset + 1)).line]!.text;

    /// Lines 201 to 260 are new, and replace 60 old ones.
    final now = [
      for (var i = 1; i <= 500; i++)
        CodeLine(
          'line $i',
          number: i,
          kind: i > 200 && i <= 260 ? LineKind.added : LineKind.context,
        ),
    ];
    final removed = [
      for (var i = 201; i <= 260; i++)
        CodeLine('old $i', number: i, kind: LineKind.removed),
    ];
    final unified = [...now.take(200), ...removed, ...now.skip(200)];
    final before = [
      for (final line in now)
        line.kind == LineKind.added
            ? removed[line.number! - 201]
            : CodeLine(line.text, number: line.number),
    ];

    Future<void> scrollTo(WidgetTester tester, int row) async {
      final scroll = tester
          .widget<CustomScrollView>(find.byType(CustomScrollView))
          .controller!;
      scroll.jumpTo(
        row * CodeMetrics(fontSize: 13, highestNumber: 1).lineHeight,
      );
      await tester.pumpAndSettle();
    }

    testWidgets('below a toolbar of another height', (tester) async {
      final controller = newController();
      var view = await show(
        tester,
        now,
        controller: controller,
        key: const Key('a'),
      );
      await scrollTo(tester, 100);
      expect(topLine(view, now), 'line 101');
      view = await show(
        tester,
        now,
        controller: controller,
        topInset: 40,
        key: const Key('b'),
      );
      expect(topLine(view, now, inset: 40), 'line 101');
    });

    testWidgets('among removed lines', (tester) async {
      final controller = newController();
      var view = await show(
        tester,
        unified,
        controller: controller,
        key: const Key('unified'),
      );
      await scrollTo(tester, 230);
      expect(topLine(view, unified), 'old 231');
      view = await show(
        tester,
        now,
        oldLines: before,
        controller: controller,
        key: const Key('both'),
      );
      expect(topLine(view, before), 'old 231');
      view = await show(
        tester,
        unified,
        controller: controller,
        key: const Key('unified'),
      );
      expect(topLine(view, unified), 'old 231');

      // The full file has no removed lines. The added ones that replace them
      // come up from far below.
      view = await show(
        tester,
        now,
        controller: controller,
        key: const Key('full'),
      );
      final top = view.positionAt(const Offset(60, bar + 1)).line;
      expect(now[top].number, inInclusiveRange(198, 201));
    });

    testWidgets('when lines are added above during a fling', (tester) async {
      final some = now.sublist(50);
      final view = await show(tester, some);
      await tester.fling(find.byType(CodeView), const Offset(0, -300), 3000);
      await tester.pump(const Duration(milliseconds: 100));
      final top = topLine(view, some);
      await show(tester, now);
      expect(topLine(view, now), top);
      await tester.pumpAndSettle();
      expect(topLine(view, now), top);
    });

    testWidgets('when lines are added on the way to a change', (tester) async {
      final controller = newController();
      final some = now.sublist(50);
      final view = await show(tester, some, controller: controller);
      controller.nextChange();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));
      await show(tester, now, controller: controller);
      await tester.pumpAndSettle();
      // Two lines above the change.
      expect(topLine(view, now), 'line 199');
      expect(controller.hasNextChange, isFalse);
    });

    testWidgets('when lines are added during a pinch', (tester) async {
      final some = now.sublist(50);
      final view = await show(tester, some);
      await scrollTo(tester, 100);
      const centre = Offset(300, 300);
      final (a, b) = await pinchStart(tester, centre, 50);
      await a.moveTo(centre - const Offset(0, 60));
      await b.moveTo(centre + const Offset(0, 60));
      await tester.pump();
      final line = some[view.positionAt(centre).line].text;
      await show(tester, now);
      expect(now[view.positionAt(centre).line].text, line);
      await a.moveTo(centre - const Offset(0, 80));
      await b.moveTo(centre + const Offset(0, 80));
      await tester.pump();
      expect(now[view.positionAt(centre).line].text, line);
      await a.up();
      await b.up();
      await tester.pumpAndSettle();
    });

    testWidgets('when wrapped lines get another width or size', (tester) async {
      addTearDown(tester.view.reset);
      final wide = [
        for (var i = 1; i <= 300; i++)
          CodeLine('$i ${'word ' * 20}', number: i),
      ];
      final view = await show(tester, wide, oldLines: wide);
      await tester.drag(find.byType(CodeView), const Offset(0, -3000));
      await tester.pumpAndSettle();
      final top = topLine(view, wide);
      tester.view
        ..devicePixelRatio = 1
        ..physicalSize = const Size(500, 600);
      await tester.pumpAndSettle();
      expect(topLine(view, wide), top);
      await show(tester, wide, oldLines: wide, textScale: 1.6);
      await tester.pumpAndSettle();
      expect(topLine(view, wide), top);
    });
  });

  ScrollPosition scrollOf(WidgetTester tester) => tester
      .widget<CustomScrollView>(find.byType(CustomScrollView))
      .controller!
      .position;

  final lineHeight = CodeMetrics(fontSize: 13, highestNumber: 1).lineHeight;

  testWidgets('a very long wrapped line stays in place', (tester) async {
    addTearDown(tester.view.reset);
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(800, 600);
    final controller = CodeViewController();
    addTearDown(controller.dispose);
    final lines = [
      for (var i = 1; i <= 100; i++)
        CodeLine(i == 50 ? 'word ' * 800 : 'line $i', number: i),
    ];
    Future<CodeViewState> show({required bool both}) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CodeView(
              key: ValueKey(both),
              lines: lines,
              oldLines: both ? lines : null,
              controller: controller,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      return tester.state(find.byType(CodeView));
    }

    var view = await show(both: true);
    scrollOf(tester).jumpTo((49 + 40) * lineHeight);
    await tester.pumpAndSettle();
    int top() => view.positionAt(const Offset(60, 1)).line;
    expect(top(), 49);
    tester.view.physicalSize = const Size(1600, 600);
    await tester.pumpAndSettle();
    expect(top(), 49);
    view = await show(both: false);
    expect(top(), 49);
  });

  testWidgets('from lines removed at the end, another view shows its end', (
    tester,
  ) async {
    final controller = CodeViewController();
    addTearDown(controller.dispose);
    final kept = numbered(500);
    final all = [
      ...kept,
      for (var i = 501; i <= 600; i++)
        CodeLine('old $i', number: i, kind: LineKind.removed),
    ];
    Future<void> show(List<CodeLine> lines) => tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CodeView(
            key: ValueKey(lines.length),
            lines: lines,
            controller: controller,
          ),
        ),
      ),
    );
    await show(all);
    scrollOf(tester).jumpTo(548 * lineHeight);
    await tester.pumpAndSettle();
    await show(kept);
    await tester.pumpAndSettle();
    expect(paintedLine(499), findsOne);
  });

  testWidgets('the arrows return after a message took the place of the code', (
    tester,
  ) async {
    final controller = CodeViewController();
    addTearDown(controller.dispose);
    final code = ValueNotifier(true);
    addTearDown(code.dispose);
    final lines = [
      for (var i = 1; i <= 500; i++)
        CodeLine(
          'line $i',
          number: i,
          kind: i == 200 ? LineKind.added : LineKind.context,
        ),
    ];
    // The toolbar is built once, as on the real screen.
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              CodeToolbar(title: 'a.ts', controller: controller),
              Expanded(
                child: ValueListenableBuilder(
                  valueListenable: code,
                  builder: (_, isCode, _) => isCode
                      ? CodeView(lines: lines, controller: controller)
                      : const Text('Loading'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    bool canGoOn() =>
        tester
            .widget<IconButton>(
              find.widgetWithIcon(IconButton, Icons.arrow_downward),
            )
            .onPressed !=
        null;
    expect(canGoOn(), isTrue);
    code.value = false;
    await tester.pumpAndSettle();
    expect(canGoOn(), isFalse);
    code.value = true;
    await tester.pumpAndSettle();
    expect(canGoOn(), isTrue);
  });

  testWidgets('colours that arrive do not reset the arrows', (tester) async {
    final controller = CodeViewController();
    addTearDown(controller.dispose);
    Future<CodeViewState> show() async {
      final lines = [
        for (var i = 1; i <= 500; i++)
          CodeLine(
            'line $i',
            number: i,
            kind: i % 60 == 0 ? LineKind.added : LineKind.context,
          ),
      ];
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CodeView(lines: lines, controller: controller),
          ),
        ),
      );
      await tester.pump();
      return tester.state(find.byType(CodeView));
    }

    final view = await show();
    controller.nextChange();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    await show();
    controller.nextChange();
    await tester.pumpAndSettle();
    // Two lines above the second change.
    expect(view.positionAt(const Offset(60, 5)).line + 1, 118);
  });

  testWidgets('knows its full height, also with rows of mixed heights', (
    tester,
  ) async {
    final lines = [
      for (var i = 1; i <= 200; i++)
        CodeLine(i > 100 ? 'word ' * 50 : 'x', number: i),
    ];
    Future<ScrollPosition> show(Map<int, Widget> insets) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CodeView(lines: lines, oldLines: lines, insets: insets),
          ),
        ),
      );
      await tester.pumpAndSettle();
      return scrollOf(tester);
    }

    const inset = SizedBox(height: 50);
    final position = await show(const {20: inset});
    final extent = position.maxScrollExtent;
    // Only the numbers of rows around the comment change.
    await show(const {10: inset});
    expect(position.maxScrollExtent, extent);
    position.jumpTo(extent);
    await tester.pumpAndSettle();
    expect(position.maxScrollExtent, extent);
    expect(paintedLine(199), findsOne);
  });

  testWidgets('the arrows follow a change of the text size', (tester) async {
    final controller = CodeViewController();
    addTearDown(controller.dispose);
    // These fit on the screen until the text gets larger.
    final lines = [
      for (var i = 1; i <= 25; i++)
        CodeLine(
          'line $i',
          number: i,
          kind: i == 24 ? LineKind.added : LineKind.context,
        ),
    ];
    Future<void> show(double scale) async {
      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery.withClampedTextScaling(
            minScaleFactor: scale,
            maxScaleFactor: scale,
            child: Scaffold(
              body: CodeView(lines: lines, controller: controller),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    await show(1);
    expect(controller.hasNextChange, isFalse);
    await show(2);
    expect(controller.hasNextChange, isTrue);
  });

  testWidgets('turning the phone during a fling is fine', (tester) async {
    addTearDown(tester.view.reset);
    final controller = CodeViewController();
    addTearDown(controller.dispose);
    final lines = [
      for (var i = 1; i <= 100; i++) CodeLine('word ' * 30, number: i),
    ];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              CodeToolbar(title: 'a.ts', controller: controller),
              Expanded(
                child: CodeView(
                  lines: lines,
                  oldLines: lines,
                  controller: controller,
                ),
              ),
            ],
          ),
        ),
      ),
    );
    final position = scrollOf(tester);
    position.jumpTo(position.maxScrollExtent - 300);
    await tester.pump();
    await tester.fling(find.byType(CodeView), const Offset(0, -100), 1500);
    await tester.pump(const Duration(milliseconds: 50));
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(1600, 1200);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('without a view, the bars show and the zoom can be reset', (
    tester,
  ) async {
    final controller = CodeViewController(zoom: 2);
    addTearDown(controller.dispose);
    Future<void> show(Widget view) =>
        tester.pumpWidget(MaterialApp(home: Scaffold(body: view)));
    await show(CodeView(lines: numbered(500), controller: controller));
    await tester.drag(find.byType(CodeView), const Offset(0, -300));
    await tester.pumpAndSettle();
    expect(controller.toolbarVisible, isFalse);
    await show(const Text('Too large'));
    await tester.pump();
    expect(controller.toolbarVisible, isTrue);
    expect(controller.hasNextChange, isFalse);
    controller.resetZoom();
    expect(controller.zoom, 1);
    await show(CodeView(lines: numbered(500), controller: controller));
    expect(tester.state<CodeViewState>(find.byType(CodeView)).zoom, 1);
  });

  testWidgets('the sideways scrollbar stays above the bar at the bottom', (
    tester,
  ) async {
    final controller = CodeViewController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CodeView(
            lines: [
              for (var i = 1; i <= 100; i++) CodeLine('x' * 300, number: i),
            ],
            controller: controller,
            bottomInset: 44,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    EdgeInsets padding() =>
        tester.widget<RawScrollbar>(find.byType(RawScrollbar)).padding!
            as EdgeInsets;
    expect(padding().bottom, 44);
    await tester.drag(find.byType(CodeView), const Offset(0, -300));
    await tester.pumpAndSettle();
    expect(padding().bottom, 0);
  });

  testWidgets('removed lines are red and added lines green', (tester) async {
    await open(tester, [
      CodeLine('old', number: 1, kind: LineKind.removed),
      CodeLine('new', number: 1, kind: LineKind.added),
    ]);
    // Background, line number background and the bar at the left.
    expect(
      paintedLine(0),
      paints
        ..rect(color: AppColors.light.removedGround)
        ..rect(color: CodeColors.light.removedGutter)
        ..rect(color: CodeColors.light.removedMark),
    );
    expect(
      paintedLine(1),
      paints
        ..rect(color: AppColors.light.addedGround)
        ..rect(color: CodeColors.light.addedGutter)
        ..rect(color: CodeColors.light.addedMark),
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
              ? LineKind.removed
              : i == 21
              ? LineKind.added
              : LineKind.context,
        ),
    ]);
    expect(
      find.descendant(
        of: find.byType(ChangeTrack),
        matching: find.byType(CustomPaint),
      ),
      paints
        ..rect(color: CodeColors.light.track)
        ..rect(color: CodeColors.light.removedMark)
        ..rect(color: CodeColors.light.addedMark)
        ..rrect(),
    );
  });

  testWidgets('the track shows where comments are', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: CodeView(
          lines: [for (var i = 0; i < 100; i++) CodeLine('x', number: i + 1)],
          insets: const {
            -1: SizedBox(height: 20),
            49: SizedBox(height: 20),
            99: SizedBox(height: 20),
          },
          comments: const {-1: false, 49: true, 99: false},
        ),
      ),
    );
    await tester.pumpAndSettle();
    PaintPattern bubble(double top, Color color) =>
        paints..something((method, arguments) {
          if (method != #drawPath) return false;
          final [Path path, Paint paint] = arguments;
          return paint.style == PaintingStyle.fill &&
              paint.color.toARGB32() == color.toARGB32() &&
              (path.getBounds().top - top).abs() < 1;
        });
    final track = find.descendant(
      of: find.byType(ChangeTrack),
      matching: find.byType(CustomPaint),
    );
    const colors = AppColors.light;
    // 100 lines and three widgets of 20, and 80 of empty room, on 600.
    expect(track, bubble(0, colors.link));
    expect(track, bubble(1020 / 2140 * 600, colors.outline));
    expect(track, bubble(2040 / 2140 * 600, colors.link));
  });

  group('selection text', () {
    test('keeps tabs, non-Latin text and empty lines', () {
      final lines = [
        CodeLine('\tif (a) {'),
        CodeLine(''),
        CodeLine('\t\t// Ačiū 配信 👩‍💻'),
      ];
      final selection = CodeSelectionController([lines])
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
      final selection = CodeSelectionController([
        [CodeLine('a'), CodeLine('bc')],
      ])..select(const CodePosition(0, 0), const CodePosition(1, 1));
      final coloured = [
        [CodeLine('a', number: 1), CodeLine('bc')],
      ];
      expect(selection.replaceLines(coloured), isTrue);
      expect(selection.text, 'a\nb');
      final different = [
        [CodeLine('a'), CodeLine('xx')],
      ];
      expect(selection.replaceLines(different), isFalse);
      expect(selection.isEmpty, isTrue);
    });

    test('leaves out places where only the other side has a line', () {
      final old = [CodeLine('a'), null, CodeLine('c')];
      final now = [CodeLine('a'), CodeLine('b'), CodeLine('c')];
      final selection = CodeSelectionController([old, now]);
      const start = CodePosition(0, 0), end = CodePosition(2, 1);
      selection.select(start, end, column: 0);
      expect(selection.text, 'a\nc');
      selection.select(start, end, column: 1);
      expect(selection.text, 'a\nb\nc');
    });

    test('finds the word before a Windows line break', () {
      final selection = CodeSelectionController([
        [CodeLine('return x;\r')],
      ]);
      final (start, end) = selection.wordAt(const CodePosition(0, 9));
      expect((start.offset, end.offset), (8, 9));
    });

    test('finds words of any length in a very long line', () {
      // Longer than what is searched first, with an emoji at every border.
      final words = [
        for (var i = 0; i < 20000; i++)
          i % 1000 == 500 ? 'x' * 3000 : ['name$i', '😀😀', '({['][i % 3],
      ];
      final selection = CodeSelectionController([
        [CodeLine(words.join(' '))],
      ]);
      var at = 0;
      for (final (index, word) in words.indexed) {
        if (index % 97 == 0 || word.length == 3000) {
          for (final offset in [at, at + word.length - 1]) {
            final (start, end) = selection.wordAt(CodePosition(0, offset));
            expect((start.offset, end.offset), (at, at + word.length));
          }
        }
        at += word.length + 1;
      }
      final (start, end) = selection.wordAt(CodePosition(0, at - 1));
      expect((start.offset, end.offset), (at - 1 - words.last.length, at - 1));
    });

    test('maps tabs to columns and back', () {
      final line = CodeLine('\tab\tc');
      expect(line.display, '    ab  c');
      expect(line.toDisplay(1), 4);
      expect(line.toDisplay(4), 8);
      for (var i = 0; i <= line.text.length; i++) {
        expect(line.toSource(line.toDisplay(i)), i);
      }
      // Every place on a tab belongs to that tab.
      expect(
        [for (var i = 0; i < 9; i++) line.characterAt(i)],
        [
          ...[0, 0, 0, 0],
          ...[1, 2, 3, 3, 4],
        ],
      );
    });

    test('cuts long lines at spaces, or anywhere when there are none', () {
      List<String> cut(String text, int width) {
        final line = CodeLine(text);
        final starts = line.partsFor(width);
        return [
          for (var i = 0; i < starts.length; i++)
            line.display.substring(
              starts[i],
              i + 1 < starts.length ? starts[i + 1] : null,
            ),
        ];
      }

      expect(cut('short', 10), ['short']);
      expect(cut('', 10), ['']);
      expect(cut('const x = await post();', 10), [
        'const x = ',
        'await ',
        'post();',
      ]);
      expect(cut('abcdefghijklmnopqrstuvw', 10), [
        'abcdefghij',
        'klmnopqrst',
        'uvw',
      ]);
      // Not right after the indentation, which would leave an empty line.
      expect(cut('        veryLongName();', 12), [
        '        very',
        'LongName();',
      ]);
      // Not inside an emoji. Wide characters take two columns.
      expect(cut('配信に失敗しました', 8), ['配信に失', '敗しまし', 'た']);
      expect(cut('ab👩‍💻👩‍💻', 12), ['ab👩‍💻', '👩‍💻']);
    });
  });

  group('comments', () {
    final chosen = <(int, int, int)>[];
    final wide = GlobalKey();
    late CodeViewState view;

    Future<void> pumpSplit(
      WidgetTester tester, {
      (int, int)? focus,
      bool focusesInset = false,
      bool isFocusHigh = false,
      double height = 390,
      double split = 0.5,
    }) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(844, 390);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(),
          home: Scaffold(
            body: Align(
              alignment: Alignment.topCenter,
              child: SizedBox(
                height: height,
                child: CodeView(
                  oldLines: _oldSide,
                  lines: _newSide,
                  split: split,
                  onComment: (column, first, last) =>
                      chosen.add((column, first, last)),
                  focus: focus,
                  focusedInset: focusesInset ? wide : null,
                  isFocusHigh: isFocusHigh,
                  insets: {
                    2: SingleChildScrollView(
                      key: wide,
                      scrollDirection: Axis.horizontal,
                      child: Container(
                        width: 3000,
                        height: 60,
                        color: Colors.amber,
                      ),
                    ),
                  },
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      view = tester.state(find.byType(CodeView));
    }

    setUp(chosen.clear);

    testWidgets('a line number on either side chooses its line', (
      tester,
    ) async {
      await pumpSplit(tester);
      await tester.tapAt(const Offset(10, 30));
      await tester.tapAt(const Offset(430, 50));
      // The old side has nothing in the third row.
      await tester.tapAt(const Offset(10, 50));
      // On the code, and on a comment.
      await tester.tapAt(const Offset(200, 30));
      await tester.tapAt(const Offset(10, 90));
      await tester.pumpAndSettle();
      expect(chosen, [(0, 1, 1), (1, 2, 2)]);

      // With selected text, a tap only clears the selection.
      view.selection.select(const CodePosition(0, 0), const CodePosition(0, 3));
      await tester.pumpAndSettle();
      await tester.tapAt(const Offset(10, 30));
      await tester.pumpAndSettle();
      expect(view.selection.isEmpty, isTrue);
      expect(chosen, hasLength(2));
    });

    testWidgets('a tap that only stops the code chooses nothing', (
      tester,
    ) async {
      await pumpSplit(tester);
      await tester.fling(find.byType(CodeView), const Offset(0, -200), 1500);
      await tester.pump(const Duration(milliseconds: 50));
      final before = view.caretAt(const CodePosition(0, 0)).dy;
      await tester.tapAt(const Offset(10, 200));
      await tester.pumpAndSettle();
      expect(view.caretAt(const CodePosition(0, 0)).dy, closeTo(before, 2));
      expect(chosen, isEmpty);
      await tester.tapAt(const Offset(10, 200));
      await tester.pumpAndSettle();
      expect(chosen, hasLength(1));
    });

    testWidgets('wide content also scrolls under the separator', (
      tester,
    ) async {
      await pumpSplit(tester);
      final before = tester
          .getTopLeft(
            find.descendant(
              of: find.byKey(wide),
              matching: find.byType(Container),
            ),
          )
          .dx;
      await tester.dragFrom(const Offset(422, 90), const Offset(-80, 0));
      await tester.pumpAndSettle();
      expect(
        tester
            .getTopLeft(
              find.descendant(
                of: find.byKey(wide),
                matching: find.byType(Container),
              ),
            )
            .dx,
        lessThan(before - 40),
      );
    });

    testWidgets('wide content scrolls over a side that scrolls as well', (
      tester,
    ) async {
      await pumpSplit(tester, split: 0.2);
      double left() => tester
          .getTopLeft(
            find.descendant(
              of: find.byKey(wide),
              matching: find.byType(Container),
            ),
          )
          .dx;
      expect(left(), 0);
      await tester.dragFrom(const Offset(100, 90), const Offset(-80, 0));
      await tester.pumpAndSettle();
      expect(left(), lessThan(-40));
    });

    testWidgets('what is written about stays in sight', (tester) async {
      await pumpSplit(tester);
      bool isVisible(int row, double height) {
        final bottom = view.caretAt(CodePosition(row, 0)).dy;
        return bottom > 0 && bottom <= height;
      }

      const focus = (15, 15);
      expect(isVisible(15, 390), isTrue);
      expect(isVisible(15, 150), isFalse);
      await pumpSplit(tester, height: 390, focus: focus);
      expect(view.caretAt(const CodePosition(0, 0)).dy, 20);
      await pumpSplit(tester, height: 150, focus: focus);
      expect(isVisible(15, 150), isTrue);

      // Scrolling away is still possible.
      await tester.drag(find.byType(CodeView), const Offset(0, 300));
      await tester.pumpAndSettle();
      expect(view.caretAt(const CodePosition(0, 0)).dy, 20);

      // In the upper half.
      await tester.pumpWidget(const SizedBox());
      await pumpSplit(tester, focus: (30, 30), isFocusHigh: true);
      expect(isVisible(30, 390 / 2 + 10), isTrue);
      await tester.pumpWidget(const SizedBox());

      // The whole comment below a line.
      await pumpSplit(tester, height: 90, focusesInset: true);
      expect(tester.getBottomLeft(find.byKey(wide)).dy, lessThanOrEqualTo(90));
    });
  });

  group('wrapping one column', () {
    Future<CodeViewState> openWrapped(
      WidgetTester tester,
      List<CodeLine> lines, {
      bool wraps = true,
    }) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(Brightness.light),
          home: Scaffold(
            body: CodeView(lines: lines, wraps: wraps),
          ),
        ),
      );
      await tester.pumpAndSettle();
      return tester.state(find.byType(CodeView));
    }

    testWidgets('only a part of a huge line is built and drawn', (
      tester,
    ) async {
      // Every word tells where it is.
      final text = [for (var i = 0; i < 40000; i++) 'word$i'].join(' ');
      final view = await openWrapped(tester, [
        CodeLine('first', number: 1),
        CodeLine(text, number: 2),
        CodeLine('last', number: 3),
      ]);
      Iterable<CodeRowPainter> painters() => tester
          .widgetList<CustomPaint>(find.byType(CustomPaint))
          .map((each) => each.painter)
          .whereType<CodeRowPainter>();
      expect(painters().length, lessThan(6));

      await tester.drag(find.byType(CodeView), const Offset(0, -20000));
      await tester.pumpAndSettle();
      expect(painters().length, lessThan(6));
      expect(painters().every((each) => each.piece.first > 0), isTrue);
      final semantics = tester.ensureSemantics();
      final spoken = tester.getSemantics(
        find
            .byWidgetPredicate(
              (w) => w is CustomPaint && w.painter is CodeRowPainter,
            )
            .first,
      );
      expect(spoken.label, contains('word'));
      expect(spoken.label.length * 10, lessThan(text.length));
      semantics.dispose();

      // A long press selects the word under the finger.
      const place = Offset(300, 300);
      await tester.longPressAt(place);
      await tester.pumpAndSettle();
      expect(view.selection.text, matches(r'^word\d+$'));
      expect(view.positionAt(place).line, 1);
      expect(view.caretAt(view.selection.start).dy, closeTo(place.dy, 24));
    });

    testWidgets('keeps the place in the file', (tester) async {
      final lines = [
        for (var i = 1; i <= 300; i++)
          CodeLine(i.isEven ? 'long words ' * 40 : 'short', number: i),
      ];
      final view = await openWrapped(tester, lines, wraps: false);
      await tester.drag(find.byType(CodeView), const Offset(0, -2000));
      await tester.pumpAndSettle();
      int top() => view.positionAt(const Offset(100, 5)).line;
      final before = top();
      expect(before, greaterThan(50));
      // Even numbers are at odd places.
      final long = before.isOdd ? before + 2 : before + 1;
      final height = tester.getSize(paintedLine(long)).height;
      await openWrapped(tester, lines);
      expect(top(), closeTo(before, 1));
      expect(tester.getSize(paintedLine(long)).height, greaterThan(height));
      await openWrapped(tester, lines, wraps: false);
      expect(top(), closeTo(before, 1));
    });
  });
}

final _oldSide = [
  for (var i = 0; i < 40; i++)
    i == 2 ? null : CodeLine('old line $i xxxxx', number: i + 1),
];
final _newSide = [
  for (var i = 0; i < 40; i++) CodeLine('new line $i', number: i + 1),
];
