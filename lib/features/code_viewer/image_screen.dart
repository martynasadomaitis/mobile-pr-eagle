import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app/theme.dart';
import '../../app/widgets/toolbar.dart';
import 'file_versions.dart';
import 'zoomable_image.dart';

/// One image on the whole screen. A tap hides the toolbar or brings it back.
class ImageScreen extends StatefulWidget {
  const ImageScreen(
    this.picture, {
    super.key,
    required this.isSvg,
    required this.title,
    required this.about,
  });

  final Picture picture;
  final bool isSvg;
  final String title;
  final String about;

  @override
  State<ImageScreen> createState() => _ImageScreenState();
}

class _ImageScreenState extends State<ImageScreen> {
  final _showsToolbar = ValueNotifier(true);

  @override
  void initState() {
    super.initState();
    StatusBar.hide(this);
  }

  @override
  void dispose() {
    StatusBar.release(this);
    _showsToolbar.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnnotatedRegion<SystemUiOverlayStyle>(
    value: SystemUiOverlayStyle.light,
    child: Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        fit: StackFit.expand,
        children: [
          ZoomableImage(
            widget.picture,
            isSvg: widget.isSvg,
            label: widget.title,
            // Clear of a camera, until it is zoomed.
            padding: MediaQuery.paddingOf(context),
            // It always stays for a screen reader.
            onTap: MediaQuery.accessibleNavigationOf(context)
                ? null
                : () => _showsToolbar.value = !_showsToolbar.value,
          ),
          Align(
            alignment: Alignment.topCenter,
            child: SlidingBar(
              changes: _showsToolbar,
              isVisible: () => _showsToolbar.value,
              child: ColoredBox(
                color: context.colors.bar,
                child: SafeArea(
                  bottom: false,
                  child: MediaQuery.withClampedTextScaling(
                    maxScaleFactor: 1.2,
                    child: Toolbar(
                      title: widget.title,
                      subtitle: Text(widget.about),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    ),
  );
}
