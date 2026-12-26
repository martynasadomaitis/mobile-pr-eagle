import 'dart:ui' show FrameTiming;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:pr_eagle/app/app.dart';
import 'package:pr_eagle/core/highlight/highlighter.dart';
import 'package:pr_eagle/features/code_viewer/code_view.dart';
import 'package:pr_eagle/git_providers/session.dart';

/// Measures frame times on a 5,000-line file. Run it in profile mode:
/// flutter drive --profile --driver=test_driver/integration_test.dart
///   --target=integration_test/code_viewer_speed_test.dart
void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized()
    ..framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;

  testWidgets('scrolls, zooms and selects smoothly', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sessionProvider.overrideWithBuild(
            (_, _) => const Session(isDemo: true),
          ),
        ],
        child: const PrEagleApp(),
      ),
    );
    await tester.pumpAndSettle();
    Future<void> tap(Finder target) async {
      for (var i = 0; i < 100 && target.evaluate().isEmpty; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      await tester.pumpAndSettle();
      await tester.tap(target);
      await tester.pumpAndSettle();
    }

    await tap(find.textContaining('Lock ledger rows'));
    await tap(find.textContaining('Files'));
    await tap(find.textContaining('lock.ts'));
    await tap(find.text('Full file'));
    final code = find.byType(CodeView);
    for (var i = 0; i < 100 && code.evaluate().isEmpty; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    await tester.pumpAndSettle();
    final lines = tester.widget<CodeView>(code).lines;
    expect(lines.length, greaterThan(5000));
    // The phone can have another one from before.
    tester.widget<CodeView>(code).controller!.resetZoom();
    await tester.pumpAndSettle();

    final source = lines.map((line) => line!.text).join('\n');
    final watch = Stopwatch()..start();
    await highlightInBackground(source, 'typescript');
    debugPrint('SPEED colours: ${watch.elapsedMilliseconds} ms');
    final area = tester.getRect(code);

    Future<void> measure(String name, Future<void> Function() action) async {
      final frames = <FrameTiming>[];
      void collect(List<FrameTiming> timings) => frames.addAll(timings);
      binding.addTimingsCallback(collect);
      await action();
      // Frame timings arrive in batches, up to a second late.
      await Future<void>.delayed(const Duration(milliseconds: 1200));
      binding.removeTimingsCallback(collect);
      String ms(Duration Function(FrameTiming) of) {
        final sorted = [for (final f in frames) of(f).inMicroseconds / 1000]
          ..sort();
        double at(double p) => sorted[((sorted.length - 1) * p).round()];
        return 'median ${at(.5).toStringAsFixed(1)}, '
            'p90 ${at(.9).toStringAsFixed(1)}, '
            'p99 ${at(.99).toStringAsFixed(1)} ms';
      }

      debugPrint(
        'SPEED $name: ${frames.length} frames; '
        'build ${ms((f) => f.buildDuration)}; '
        'raster ${ms((f) => f.rasterDuration)}',
      );
    }

    await measure('fling', () async {
      for (var i = 0; i < 4; i++) {
        await tester.fling(code, const Offset(0, -500), 6000);
        await Future<void>.delayed(const Duration(milliseconds: 700));
      }
      await tester.pumpAndSettle();
    });

    Future<void> pinch(double from, double to) async {
      final a = await tester.startGesture(
        area.center - Offset(0, from),
        pointer: 11,
      );
      final b = await tester.startGesture(
        area.center + Offset(0, from),
        pointer: 12,
      );
      for (var i = 1; i <= 60; i++) {
        final half = from + (to - from) * i / 60;
        await a.moveTo(area.center - Offset(0, half));
        await b.moveTo(area.center + Offset(0, half));
        await tester.pump(const Duration(milliseconds: 16));
      }
      await a.up();
      await b.up();
    }

    await measure('pinch', () async {
      await pinch(80, 180);
      await pinch(180, 60);
      await tester.pumpAndSettle();
    });

    final view = tester.state<CodeViewState>(code);
    view.widget.controller!.resetZoom();
    await tester.pumpAndSettle();
    await measure('select and auto-scroll', () async {
      final press = await tester.startGesture(area.center);
      await tester.pump(const Duration(milliseconds: 700));
      await press.moveTo(Offset(area.center.dx, area.bottom - 4));
      await Future<void>.delayed(const Duration(seconds: 3));
      await press.up();
      await tester.pumpAndSettle();
    });
    expect(
      view.selection.end.line - view.selection.start.line,
      greaterThan(100),
    );
    view.selection.clear();

    // Both versions of the whole file, where every move wraps all lines again.
    // Scrolling up brings the toolbar back.
    await tester.drag(code, const Offset(0, 100));
    await tester.pumpAndSettle();
    await tap(find.text('Diff'));
    final showAll = find.byTooltip('Show all unchanged lines');
    final wasOff = showAll.evaluate().isNotEmpty;
    if (wasOff) await tap(showAll);
    await tap(find.byTooltip('Turn to landscape'));
    for (var i = 0; i < 50 && find.text('Unified').evaluate().isEmpty; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    await tester.pumpAndSettle();
    expect(tester.widget<CodeView>(code).oldLines!.length, greaterThan(5000));
    final wide = tester.getRect(code);
    final split = tester.widget<CodeView>(code).split;
    final start = Offset(wide.left + (wide.width - 14) * split, wide.center.dy);
    await measure('separator', () async {
      final drag = await tester.startGesture(start);
      for (final x in [
        for (var i = 1; i <= 60; i++) -i,
        for (var i = 60; i >= 0; i--) -i,
      ]) {
        await drag.moveTo(start + Offset(x * 3, 0));
        await tester.pump(const Duration(milliseconds: 16));
      }
      await drag.up();
      await tester.pumpAndSettle();
    });
    // Leaves the phone's settings as they were, except for the zoom.
    if (wasOff) await tap(find.byTooltip('Hide unchanged lines'));
  });
}
