import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../../app/theme.dart';
import '../../core/file_size.dart';
import '../../core/models.dart';
import '../../git_providers/providers.dart';
import 'both_versions.dart';
import 'file_versions.dart';

/// An image before and after the change: below each other, or beside each other
/// on a phone held sideways. Both have the same scale, and zoom and move
/// together.
class ImageComparison extends StatelessWidget {
  const ImageComparison(this.version, {super.key});

  final FileVersion version;

  @override
  Widget build(BuildContext context) => BothVersions(
    version,
    (file) => pictureProvider(file),
    whenTooLarge: 'This image is too large to show on a phone.',
    builder: (_, pictures) => _Panes(pictures, isSvg: version.file.isSvg),
  );
}

class _Panes extends StatefulWidget {
  const _Panes(this.pictures, {required this.isSvg});

  final Map<FileSide, Picture> pictures;
  final bool isSvg;

  @override
  State<_Panes> createState() => _PanesState();
}

class _PanesState extends State<_Panes> {
  /// One for each way to hold the phone, because the images are elsewhere then.
  final _zooms = {
    for (final axis in Axis.values) axis: TransformationController(),
  };

  @override
  void dispose() {
    for (final zoom in _zooms.values) {
      zoom.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final pictures = widget.pictures;
    final sizes = pictures.values.map((each) => each.size).nonNulls;
    final largest = sizes.fold(
      Size.zero,
      (most, size) => Size(
        math.max(most.width, size.width),
        math.max(most.height, size.height),
      ),
    );
    final old = pictures[FileSide.old], now = pictures[FileSide.now];
    return LayoutBuilder(
      builder: (context, box) {
        final direction = box.maxWidth > box.maxHeight
            ? Axis.horizontal
            : Axis.vertical;
        return Flex(
          direction: direction,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final MapEntry(key: side, value: picture)
                in pictures.entries) ...[
              if (side == FileSide.now && old != null)
                SizedBox.square(
                  dimension: 1,
                  child: ColoredBox(color: context.colors.divider),
                ),
              Expanded(
                child: _Pane(
                  picture,
                  name: side == FileSide.old ? 'Old' : 'New',
                  change: side == FileSide.now && old != null
                      ? sizeChangeLabel(old.bytes.length, now!.bytes.length)
                      : null,
                  isSvg: widget.isSvg,
                  largest: largest,
                  zoom: _zooms[direction]!,
                ),
              ),
            ],
          ],
        );
      },
    );
  }
}

/// One version of an image, below its name and size.
class _Pane extends StatelessWidget {
  const _Pane(
    this.picture, {
    required this.name,
    required this.change,
    required this.isSvg,
    required this.largest,
    required this.zoom,
  });

  final Picture picture;
  final String name;

  /// How the size has changed, if there is another version.
  final String? change;
  final bool isSvg;

  /// What has to fit in every pane.
  final Size largest;
  final TransformationController zoom;

  static const _maxZoom = 12.0;

  /// Tiny images are drawn larger, up to this. Drawings stay sharp at any size.
  static const _maxScale = 4.0;

  /// In pixels. The memory for more could run out.
  static const _longestSide = 3000;

  @override
  Widget build(BuildContext context) {
    final size = picture.size;
    final about = [
      if (size != null) '${_number(size.width)} × ${_number(size.height)}',
      fileSizeLabel(picture.bytes.length),
      ?change,
    ].join(' · ');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Equally tall for both images, or they would differ in scale.
        Container(
          height: 10 + MediaQuery.textScalerOf(context).scale(13) * 1.5,
          color: context.colors.ground,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          alignment: Alignment.centerLeft,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: name,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  TextSpan(
                    text: '   $about',
                    style: TextStyle(color: context.colors.mutedInk),
                  ),
                ],
              ),
              style: const TextStyle(fontSize: 13),
            ),
          ),
        ),
        Expanded(
          child: size == null
              ? const _Broken()
              : InteractiveViewer(
                  transformationController: zoom,
                  maxScale: _maxZoom,
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: LayoutBuilder(
                      builder: (_, box) => Center(child: _image(size, box)),
                    ),
                  ),
                ),
        ),
      ],
    );
  }

  Widget _image(Size size, BoxConstraints box) {
    final fits = math.min(
      box.maxWidth / largest.width,
      box.maxHeight / largest.height,
    );
    final shown = size * (isSvg ? fits : math.min(fits, _maxScale));
    final label = '$name image';
    return SizedBox.fromSize(
      size: shown,
      // White where the image is transparent, also in the dark theme, because most
      // images are made for a light one.
      child: ColoredBox(
        color: Colors.white,
        child: isSvg
            ? SvgPicture(svgLoader(picture.bytes), semanticsLabel: label)
            : Image(
                image: _photo(size),
                fit: BoxFit.fill,
                filterQuality: FilterQuality.medium,
                semanticLabel: label,
                errorBuilder: (_, _, _) => const _Broken(),
              ),
      ),
    );
  }

  ImageProvider _photo(Size size) {
    final image = MemoryImage(picture.bytes);
    final shrink = _longestSide / size.longestSide;
    if (shrink >= 1) return image;
    // Not less than a pixel, for the shorter side of a very thin image.
    return ResizeImage(
      image,
      width: math.max(1, (size.width * shrink).round()),
      height: math.max(1, (size.height * shrink).round()),
    );
  }

  static String _number(double number) =>
      number.toStringAsFixed(number == number.roundToDouble() ? 0 : 1);
}

/// Takes the place of an image that cannot be read. On the ground of an image,
/// or without one.
class _Broken extends StatelessWidget {
  const _Broken();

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
