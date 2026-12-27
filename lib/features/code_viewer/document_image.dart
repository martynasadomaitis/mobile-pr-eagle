import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/widgets/markdown_text.dart';
import '../../core/markdown.dart';
import '../../core/models.dart';
import '../../git_providers/git_provider.dart';
import '../../git_providers/providers.dart';
import 'file_versions.dart';
import 'image_screen.dart';
import 'zoomable_image.dart';

/// An image file that a document shows, before or after the change.
typedef DocumentImage = ({Revision revision, String path, FileSide side});

/// Finds the image files of a changed document.
@immutable
class DocumentImages {
  const DocumentImages(this.document, this.changedFiles);

  final FileVersion document;

  /// All files that the pull request changed.
  final List<ChangedFile> changedFiles;

  /// Null when the image is not in the repository. Images on websites are not
  /// loaded, because that would tell the website who reads the document.
  DocumentImage? find(String source, FileSide side) {
    final (:revision, :file) = document;
    final isOld = side == FileSide.old;
    final path = repositoryPath(
      source,
      document: isOld ? file.oldPath ?? file.path : file.path,
    );
    if (path == null) return null;
    // One that did not change needs to load only once.
    final hasChanged =
        isOld &&
        changedFiles.any((each) => each.path == path || each.oldPath == path);
    return (
      revision: revision,
      path: path,
      side: hasChanged ? FileSide.old : FileSide.now,
    );
  }

  /// The same for images that look the same before and after the change.
  Object identityOf(String source, FileSide side) {
    final image = find(source, side);
    if (image == null) return source;
    if (image.side == FileSide.old) {
      for (final file in changedFiles) {
        final hasOnlyMoved =
            file.oldPath == image.path && file.lines == (added: 0, removed: 0);
        if (hasOnlyMoved) return (path: file.path, side: FileSide.now);
      }
    }
    return (path: image.path, side: image.side);
  }

  @override
  bool operator ==(Object other) =>
      other is DocumentImages &&
      other.document == document &&
      listEquals(other.changedFiles, changedFiles);

  @override
  int get hashCode => document.hashCode;
}

final documentImageProvider = FutureProvider.autoDispose
    .family<Picture, DocumentImage>((ref, image) async {
      final (:revision, :path, :side) = image;
      final provider = ref.watch(gitProviderProvider);
      // Loads to the end also when the reader has scrolled on.
      final keeping = ref.keepAlive();
      var isKept = false;
      try {
        final picture = await readPicture(
          await provider.repositoryFile(revision, path, side),
          isSvg: isSvgPath(path),
        );
        isKept = picture.isSmall;
        return picture;
      } finally {
        if (!isKept) keeping.close();
      }
    });

/// An image in a document. It gets smaller to fit the width, and a tap opens it
/// on the whole screen. A note takes its place while it cannot show.
class DocumentImageView extends ConsumerWidget {
  const DocumentImageView(this.image, {super.key, required this.description});

  /// Null for one that is not in the repository.
  final DocumentImage? image;
  final String description;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final image = this.image;
    if (image == null) return ImageNote('image', description);
    final name = description.isEmpty ? image.path : description;
    final loaded = ref.watch(documentImageProvider(image));
    if (loaded.hasFailed) {
      return switch (loaded.error) {
        GitException(failure: GitFailure.notFound) => ImageNote(
          'image not found',
          name,
        ),
        GitException(failure: GitFailure.tooLarge) => ImageNote(
          'image too large',
          name,
        ),
        _ => GestureDetector(
          onTap: () =>
              loadAgain(ref, image.revision.id, documentImageProvider(image)),
          child: ImageNote('image did not load, tap to try again', name),
        ),
      };
    }
    final picture = loaded.value;
    if (picture == null) return ImageNote('image', description);
    final size = picture.size;
    if (size == null) return ImageNote('image cannot be shown', name);

    // A table gives its columns as much room as they ask for.
    final screen = MediaQuery.sizeOf(context).width;
    final shown = size * math.min(1, screen / size.width);
    final isSvg = isSvgPath(image.path);
    void open() => unawaited(
      Navigator.push(
        context,
        MaterialPageRoute<void>(
          builder: (_) => ImageScreen(
            picture,
            isSvg: isSvg,
            title: name,
            about: picture.about,
          ),
        ),
      ),
    );
    return Semantics(
      container: true,
      image: true,
      label: name,
      onTap: open,
      onTapHint: 'see it on the whole screen',
      child: GestureDetector(
        excludeFromSemantics: true,
        onTap: open,
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: SizedBox.fromSize(
            size: shown,
            child: PictureImage(
              picture,
              isSvg: isSvg,
              longestSide: math.min(
                3000,
                shown.longestSide * MediaQuery.devicePixelRatioOf(context),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
