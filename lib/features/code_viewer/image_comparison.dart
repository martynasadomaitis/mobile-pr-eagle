import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme.dart';
import '../../core/file_size.dart';
import '../../core/models.dart';
import '../../git_providers/providers.dart';
import 'both_versions.dart';
import 'file_versions.dart';
import 'image_screen.dart';
import 'separator.dart';
import 'viewer_settings.dart';
import 'zoomable_image.dart';

/// An image before and after the change: below each other, or beside each other
/// on a phone held sideways. Each zooms and moves on its own, and the separator
/// between them can be dragged.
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

class _Panes extends ConsumerStatefulWidget {
  const _Panes(this.pictures, {required this.isSvg});

  final Map<FileSide, Picture> pictures;
  final bool isSvg;

  @override
  ConsumerState<_Panes> createState() => _PanesState();
}

class _PanesState extends ConsumerState<_Panes> {
  static const _lineWidth = 1.0;

  /// What stays of the image that the separator is dragged over.
  static const _least = 72.0;

  /// The share of the old image while the separator is dragged.
  double? _dragged;

  void _endDrag() {
    final dragged = _dragged;
    if (dragged == null) return;
    final split = Separator.settle(dragged);
    unawaited(ref.read(imageSplitProvider.notifier).choose(split));
    setState(() => _dragged = null);
  }

  @override
  Widget build(BuildContext context) {
    final pictures = widget.pictures;
    final old = pictures[FileSide.old], now = pictures[FileSide.now];
    if (old == null || now == null) {
      return old == null ? _pane('New', now!) : _pane('Old', old);
    }
    final double split = _dragged ?? ref.watch(imageSplitProvider);
    final sizes = [?old.size, ?now.size];
    // Both have to fit in either place, for the same scale in equal places.
    final fitting = sizes.fold(
      Size.zero,
      (most, size) => Size(
        math.max(most.width, size.width),
        math.max(most.height, size.height),
      ),
    );
    return LayoutBuilder(
      builder: (context, box) {
        final isWide = box.maxWidth > box.maxHeight;
        final axis = isWide ? Axis.horizontal : Axis.vertical;
        final room = (isWide ? box.maxWidth : box.maxHeight) - _lineWidth;
        final least = math.min(_least, room / 2);
        final first = (room * split).clamp(least, room - least);
        final middle = first + _lineWidth / 2;
        const touch = Separator.touchWidth;
        return Stack(
          fit: StackFit.expand,
          children: [
            Flex(
              direction: axis,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  width: isWide ? first : null,
                  height: isWide ? null : first,
                  child: _pane('Old', old, fitting: fitting),
                ),
                SizedBox.square(
                  dimension: _lineWidth,
                  child: ColoredBox(color: context.colors.divider),
                ),
                Expanded(
                  child: _pane('New', now, fitting: fitting, before: old),
                ),
              ],
            ),
            Positioned(
              left: isWide ? middle - touch / 2 : 0,
              top: isWide ? 0 : middle - touch / 2,
              right: isWide ? null : 0,
              bottom: isWide ? 0 : null,
              width: isWide ? touch : null,
              height: isWide ? null : touch,
              child: Separator(
                axis: axis,
                position: middle,
                onDrag: (position) => setState(
                  () => _dragged =
                      (position - _lineWidth / 2).clamp(least, room - least) /
                      room,
                ),
                onDragEnd: _endDrag,
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _pane(String name, Picture picture, {Size? fitting, Picture? before}) {
    final size = picture.size;
    final title = '$name image';
    final about = [
      if (size != null) '${_number(size.width)} × ${_number(size.height)}',
      fileSizeLabel(picture.bytes.length),
      if (before != null)
        sizeChangeLabel(before.bytes.length, picture.bytes.length),
    ].join(' · ');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _PaneHeader(name, about),
        Expanded(
          child: size == null
              ? const BrokenImage()
              : ZoomableImage(
                  picture,
                  isSvg: widget.isSvg,
                  label: title,
                  fitting: fitting,
                  // Tiny images are drawn larger, up to this.
                  maxScale: 4,
                  padding: const EdgeInsets.all(12),
                  tapHint: 'see it on the whole screen',
                  onTap: () => unawaited(
                    Navigator.push(
                      context,
                      MaterialPageRoute<void>(
                        builder: (_) => ImageScreen(
                          picture,
                          isSvg: widget.isSvg,
                          title: title,
                          about: about,
                        ),
                      ),
                    ),
                  ),
                ),
        ),
      ],
    );
  }

  static String _number(double number) =>
      number.toStringAsFixed(number == number.roundToDouble() ? 0 : 1);
}

/// The name and size of an image. Equally tall for both, or the images would
/// differ in scale.
class _PaneHeader extends StatelessWidget {
  const _PaneHeader(this.name, this.about);

  final String name;
  final String about;

  /// Text that does not fit gets smaller down to this. The rest is cut off.
  static const _smallest = 0.7;

  @override
  Widget build(BuildContext context) => Container(
    height: 10 + MediaQuery.textScalerOf(context).scale(13) * 1.5,
    color: context.colors.ground,
    padding: const EdgeInsets.symmetric(horizontal: 12),
    alignment: Alignment.centerLeft,
    child: LayoutBuilder(
      builder: (context, box) => FittedBox(
        fit: BoxFit.scaleDown,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: box.maxWidth / _smallest),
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
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 13),
          ),
        ),
      ),
    ),
  );
}
