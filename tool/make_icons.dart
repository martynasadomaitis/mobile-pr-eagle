import 'dart:convert';
import 'dart:io';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:pr_eagle/app/theme.dart';
import 'package:pr_eagle/app/widgets/eagle.dart';

/// Draws the app icon in every form that Android and iOS need. Run
/// `flutter test tool/make_icons.dart` after changing the eagle.
void main() {
  test('draws the icons', () async {
    const android = 'android/app/src/main/res';
    for (final (density, size) in [
      ('mdpi', 48),
      ('hdpi', 72),
      ('xhdpi', 96),
      ('xxhdpi', 144),
      ('xxxhdpi', 192),
    ]) {
      await _draw(
        '$android/mipmap-$density/ic_launcher.png',
        size,
        isRound: true,
      );
    }
    // Newer phones use these instead, the second one for icons in the colours
    // of the wallpaper.
    _write('$android/drawable/ic_launcher_foreground.xml', EaglePainter.shapes);
    const solid = Color(0xFFFFFFFF);
    _write('$android/drawable/ic_launcher_monochrome.xml', const [
      (
        path: '${EaglePainter.head} ${EaglePainter.eye}',
        color: Color(0x80FFFFFF),
        stroke: null,
      ),
      (path: EaglePainter.beak, color: solid, stroke: null),
      (path: EaglePainter.brow, color: solid, stroke: null),
      (
        path: '${EaglePainter.iris} ${EaglePainter.pupil}',
        color: solid,
        stroke: null,
      ),
      (path: EaglePainter.glint, color: solid, stroke: null),
    ]);

    const ios = 'ios/Runner/Assets.xcassets/AppIcon.appiconset';
    final {'images': List<dynamic> images} =
        jsonDecode(File('$ios/Contents.json').readAsStringSync())
            as Map<String, dynamic>;
    for (final {
          'filename': String name,
          'size': String size,
          'scale': String scale,
        }
        in images.cast<Map<String, dynamic>>()) {
      final points = double.parse(size.split('x').first);
      final pixels = points * int.parse(scale.replaceAll('x', ''));
      // iOS rounds the corners itself.
      await _draw('$ios/$name', pixels.round(), isRound: false);
    }
  });
}

Future<void> _draw(String path, int size, {required bool isRound}) async {
  final recorder = PictureRecorder();
  final canvas = Canvas(recorder);
  final side = size.toDouble();
  if (isRound) {
    canvas
      ..translate(side * 0.03, side * 0.03)
      ..scale(0.94)
      ..clipPath(Path()..addOval(Offset.zero & Size.square(side)));
  }
  canvas.drawPaint(Paint()..color = AppColors.light.bar);
  const EaglePainter().paint(canvas, Size.square(side));
  final image = await recorder.endRecording().toImage(size, size);
  final data = await image.toByteData(format: ImageByteFormat.png);
  File(path).writeAsBytesSync(data!.buffer.asUint8List());
  image.dispose();
}

/// Writes an Android vector. Where a path crosses itself, it has a hole.
void _write(String path, List<EagleShape> shapes) {
  final parts = [
    for (final (:path, :color, :stroke) in shapes)
      stroke == null
          ? '''
    <path
        android:fillColor="${_hex(color)}"
        android:fillType="evenOdd"
        android:pathData="$path" />
'''
          : '''
    <path
        android:pathData="$path"
        android:strokeColor="${_hex(color)}"
        android:strokeLineCap="round"
        android:strokeLineJoin="round"
        android:strokeWidth="$stroke" />
''',
  ];
  final grid = EaglePainter.grid.round();
  File(path).writeAsStringSync('''
<vector xmlns:android="http://schemas.android.com/apk/res/android"
    android:width="${grid}dp"
    android:height="${grid}dp"
    android:viewportWidth="$grid"
    android:viewportHeight="$grid">
    <!-- Written by tool/make_icons.dart from lib/app/widgets/eagle.dart. -->
${parts.join()}</vector>
''');
}

String _hex(Color color) =>
    '#${color.toARGB32().toRadixString(16).padLeft(8, '0').toUpperCase()}';
