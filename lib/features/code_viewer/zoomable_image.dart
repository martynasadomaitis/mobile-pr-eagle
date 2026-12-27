import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../../app/theme.dart';
import 'file_versions.dart';

/// An image that fits its place, and can be zoomed and moved with the fingers.
class ZoomableImage extends StatefulWidget {
  const ZoomableImage(
    this.picture, {
    super.key,
    required this.isSvg,
    required this.label,
    this.fitting,
    this.maxScale = double.infinity,
    this.padding = EdgeInsets.zero,
    this.onTap,
    this.tapHint,
  });

  /// Has a size.
  final Picture picture;
  final bool isSvg;

  /// What a screen reader says.
  final String label;

  /// What has to fit instead of the image, for the same scale as another one.
  final Size? fitting;

  /// How much larger than its own size the image starts at most. Drawings stay
  /// sharp at any size, so this is not about them.
  final double maxScale;

  /// Around the image before it is zoomed.
  final EdgeInsets padding;
  final VoidCallback? onTap;

  /// What a tap does, for a screen reader.
  final String? tapHint;

  static const maxZoom = 12.0;

  @override
  State<ZoomableImage> createState() => _ZoomableImageState();
}

class _ZoomableImageState extends State<ZoomableImage> {
  final _zoom = TransformationController();

  /// The place for the image and its size there, without zoom.
  ({Size box, Size image})? _laidOut;

  @override
  void dispose() {
    _zoom.dispose();
    super.dispose();
  }

  /// Keeps the zoom, and the same part of the image in the middle, when its
  /// place gets another size.
  void _fit(Size box, Size image) {
    final before = _laidOut;
    final now = (box: box, image: image);
    if (before == now) return;
    _laidOut = now;
    final zoom = _zoom.value.getMaxScaleOnAxis();
    if (before == null || zoom <= 1) return;
    final middle = before.box.center(Offset.zero);
    // The place can be too small to show anything.
    final growth = before.image.isEmpty
        ? 0.0
        : image.width / before.image.width;
    final fromMiddle = (_zoom.toScene(middle) - middle) * growth;
    double shift(double fromMiddle, double length) {
      // As far as the edges allow.
      final most = length / 2 * (1 - 1 / zoom);
      final shown = length / 2 + fromMiddle.clamp(-most, most);
      return length / 2 - shown * zoom;
    }

    _zoom.value = Matrix4.identity()
      ..translateByDouble(
        shift(fromMiddle.dx, box.width),
        shift(fromMiddle.dy, box.height),
        0,
        1,
      )
      ..scaleByDouble(zoom, zoom, zoom, 1);
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final box = constraints.biggest;
      final size = widget.picture.size!;
      final room = widget.padding.deflateSize(box);
      final fitting = widget.fitting ?? size;
      final fits = math.max(
        0.0,
        math.min(room.width / fitting.width, room.height / fitting.height),
      );
      final image =
          size * (widget.isSvg ? fits : math.min(fits, widget.maxScale));
      _fit(box, image);
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        // The image itself has a label for it.
        excludeFromSemantics: true,
        onTap: widget.onTap,
        child: InteractiveViewer(
          transformationController: _zoom,
          maxScale: ZoomableImage.maxZoom,
          child: Padding(
            padding: widget.padding,
            child: Center(
              child: Semantics(
                container: true,
                image: true,
                label: widget.label,
                onTap: widget.onTap,
                onTapHint: widget.tapHint,
                child: SizedBox.fromSize(
                  size: image,
                  child: PictureImage(widget.picture, isSvg: widget.isSvg),
                ),
              ),
            ),
          ),
        ),
      );
    },
  );
}

/// An image that fills its place.
class PictureImage extends StatelessWidget {
  const PictureImage(
    this.picture, {
    super.key,
    required this.isSvg,
    this.longestSide = 3000,
  });

  /// Has a size.
  final Picture picture;
  final bool isSvg;

  /// In pixels. A larger image is made smaller, or the memory could run out.
  final double longestSide;

  /// White where the image is transparent, also in the dark theme, because most
  /// images are made for a light one.
  @override
  Widget build(BuildContext context) => ColoredBox(
    color: Colors.white,
    child: isSvg
        ? SvgPicture(svgLoader(picture.bytes), excludeFromSemantics: true)
        : Image(
            image: _photo(picture.size!),
            fit: BoxFit.fill,
            filterQuality: FilterQuality.medium,
            excludeFromSemantics: true,
            errorBuilder: (_, _, _) => const BrokenImage(),
          ),
  );

  ImageProvider _photo(Size size) {
    final image = MemoryImage(picture.bytes);
    final shrink = longestSide / size.longestSide;
    if (shrink >= 1) return image;
    // Not less than a pixel, for the shorter side of a very thin image.
    return ResizeImage(
      image,
      width: math.max(1, (size.width * shrink).round()),
      height: math.max(1, (size.height * shrink).round()),
    );
  }
}

/// Takes the place of an image that cannot be read. On the ground of an image,
/// or without one.
class BrokenImage extends StatelessWidget {
  const BrokenImage({super.key});

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: context.colors.surface,
    child: Center(
      child: Text(
        'This image cannot be shown.',
        textAlign: TextAlign.center,
        style: TextStyle(fontSize: 16, color: context.colors.mutedInk),
      ),
    ),
  );
}
