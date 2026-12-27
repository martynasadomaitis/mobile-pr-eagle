import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../../core/file_size.dart';
import '../../core/markdown.dart';
import '../../core/models.dart';
import '../../git_providers/git_provider.dart';
import '../../git_providers/providers.dart';

/// A changed file before or after the change.
typedef FileOnSide = ({FileVersion version, FileSide side});

/// How large the version is, in bytes.
final fileSizeProvider = FutureProvider.autoDispose.family<int, FileOnSide>((
  ref,
  file,
) async {
  final (:revision, file: changed) = file.version;
  final provider = ref.watch(gitProviderProvider);
  final size = await provider.fileSize(revision, changed, file.side);
  if (ref.mounted) ref.keepAlive();
  return size;
});

/// An image, and its size in pixels. That is null when it cannot be shown.
typedef Picture = ({Uint8List bytes, ui.Size? size});

final pictureProvider = FutureProvider.autoDispose.family<Picture, FileOnSide>((
  ref,
  file,
) async {
  final (:revision, file: changed) = file.version;
  final provider = ref.watch(gitProviderProvider);
  final picture = await readPicture(
    await provider.fileBytes(revision, changed, file.side),
    isSvg: changed.isSvg,
  );
  if (ref.mounted && picture.isSmall) ref.keepAlive();
  return picture;
});

/// Fails when showing the image would need too much memory.
Future<Picture> readPicture(Uint8List bytes, {required bool isSvg}) async {
  final size = await (isSvg ? _svgSize(bytes) : _photoSize(bytes));
  if (!isSvg && size != null && size.width * size.height > _mostPixels) {
    throw const GitException(GitFailure.tooLarge);
  }
  return (bytes: bytes, size: size);
}

extension PictureFacts on Picture {
  /// Whether to keep it in memory. Going back to a large one loads it again.
  bool get isSmall => bytes.length < 1024 * 1024;

  /// Such as `160 × 80 · 438 B`.
  String get about => [
    if (size case final size?)
      '${_number(size.width)} × ${_number(size.height)}',
    fileSizeLabel(bytes.length),
  ].join(' · ');

  static String _number(double number) =>
      number.toStringAsFixed(number == number.roundToDouble() ? 0 : 1);
}

/// Tests replace it, because they cannot wait for work in the background.
final documentReaderProvider =
    Provider<FutureOr<List<MarkdownBlock>> Function(String source)>(
      (_) => readInBackground,
    );

/// A Markdown file, ready to show and to compare.
final documentProvider = FutureProvider.autoDispose
    .family<List<MarkdownBlock>, FileOnSide>((ref, file) async {
      final (:revision, file: changed) = file.version;
      final provider = ref.watch(gitProviderProvider);
      final bytes = await provider.fileBytes(revision, changed, file.side);
      if (bytes.length > _longestDocument) {
        throw const GitException(GitFailure.tooLarge);
      }
      final read = ref.watch(documentReaderProvider);
      final blocks = await read(utf8.decode(bytes, allowMalformed: true));
      if (ref.mounted) ref.keepAlive();
      return blocks;
    });

/// In bytes. Reading a longer one would take too long.
const _longestDocument = 500 * 1024;

/// Even a small file can have many. Most formats need memory for all of them
/// before an image can be made smaller.
const _mostPixels = 50000000;

SvgStringLoader svgLoader(Uint8List bytes) =>
    SvgStringLoader(utf8.decode(bytes, allowMalformed: true));

Future<ui.Size?> _svgSize(Uint8List bytes) async {
  try {
    final info = await vg.loadPicture(svgLoader(bytes), null);
    info.picture.dispose();
    // A drawing that is as large as its surroundings has no size of its own.
    return info.size.isEmpty || !info.size.isFinite ? null : info.size;
  } on Object {
    // The package throws errors as well as exceptions for a broken file.
    return null;
  }
}

/// Reads only the start of the image.
Future<ui.Size?> _photoSize(Uint8List bytes) async {
  ui.ImmutableBuffer? buffer;
  ui.ImageDescriptor? image;
  try {
    buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
    image = await ui.ImageDescriptor.encoded(buffer);
    return ui.Size(image.width.toDouble(), image.height.toDouble());
  } on Exception {
    return null;
  } finally {
    image?.dispose();
    buffer?.dispose();
  }
}

/// Loads [provider] again for the versions of a file that failed. When the pull
/// request has changed, everything about it loads again.
void loadVersionsAgain<T>(
  WidgetRef ref,
  FileVersion version,
  FutureProvider<T> Function(FileOnSide file) provider,
) {
  for (final side in FileSide.values) {
    final each = provider((version: version, side: side));
    if (!version.file.hasVersion(side) || !ref.read(each).hasFailed) continue;
    loadAgain(ref, version.revision.id, each);
  }
}

/// Loads something about a pull request again that failed.
void loadAgain<T>(WidgetRef ref, PullRequestId id, FutureProvider<T> failed) {
  if (isOutdated(ref.read(failed).error)) {
    ref
      ..invalidate(pullRequestProvider(id))
      ..invalidate(changedFilesProvider(id));
  }
  ref.invalidate(failed);
}

/// Whether something failed because the pull request has changed.
bool isOutdated(Object? error) =>
    error is GitException && error.failure == GitFailure.conflict;
