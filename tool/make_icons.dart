import 'dart:convert';
import 'dart:io';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:pr_eagle/app/theme.dart';
import 'package:pr_eagle/app/widgets/eagle.dart';

/// Draws the app icon in every size that Android and iOS need as an image. Run
/// `flutter test tool/make_icons.dart` after changing the eagle.
///
/// Newer Android phones draw `drawable/ic_launcher_foreground.xml` instead, and
/// `ic_launcher_monochrome.xml` for icons in the colours of the wallpaper.
/// These have to be changed by hand.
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
  final area = Offset.zero & Size.square(side);
  final ground = Paint()..color = AppColors.light.bar;
  isRound
      ? canvas.drawCircle(area.center, side * 0.47, ground)
      : canvas.drawRect(area, ground);
  // The eagle is in the middle of its own square, which has some empty room.
  final eagle = side * (isRound ? 0.72 : 0.8);
  canvas.translate((side - eagle) / 2, (side - eagle) / 2);
  const EaglePainter().paint(canvas, Size.square(eagle));
  final image = await recorder.endRecording().toImage(size, size);
  final data = await image.toByteData(format: ImageByteFormat.png);
  File(path).writeAsBytesSync(data!.buffer.asUint8List());
  image.dispose();
}
