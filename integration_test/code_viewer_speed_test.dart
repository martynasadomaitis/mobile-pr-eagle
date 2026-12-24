import 'dart:ui' show FrameTiming;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:pr_eagle/app/app.dart';
import 'package:pr_eagle/features/code_viewer/code_view.dart';

/// Measures frame times on a 5,000-line file. Run it in profile mode:
/// flutter drive --profile --driver=test_driver/integration_test.dart
///   --target=integration_test/code_viewer_speed_test.dart
void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized()
    ..framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;

  testWidgets('scrolls, zooms and selects smoothly', (tester) async {
    await tester.pumpWidget(const ProviderScope(child: PrEagleApp()));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Demo options'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Code viewer prototype'));
    final code = find.byType(CodeView);
    for (var i = 0; i < 100 && code.evaluate().isEmpty; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    await tester.pumpAndSettle();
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
    view.resetZoom();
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
  });
}
