import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme.dart';
import '../../core/models.dart';
import 'reviewed_files.dart';

/// Marks a file as reviewed, or removes the mark. Tells the user when the
/// phone could not save it.
Future<void> toggleReviewed(
  BuildContext context,
  WidgetRef ref,
  PullRequestId id,
  ChangedFile file,
) => _orTell(
  ScaffoldMessenger.of(context),
  () => ref.read(reviewedFilesProvider(id).notifier).toggle(file),
);

/// Marks all [files] of a folder as reviewed, or removes their marks when all
/// have one. Offers to undo it, because a slip of the finger could lose the
/// marks of many files.
Future<void> toggleFolderReviewed(
  BuildContext context,
  PullRequestId id,
  List<ChangedFile> files,
) async {
  final messenger = ScaffoldMessenger.of(context);
  final needsTime = MediaQuery.accessibleNavigationOf(context);
  final provider = reviewedFilesProvider(id);
  final container = ProviderScope.containerOf(context, listen: false);

  /// Also works when the user has left the pull request.
  Future<void> change(Future<void> Function(ReviewedFiles marks) how) =>
      _orTell(messenger, () async {
        final using = container.listen(provider, (_, _) {});
        try {
          await how(container.read(provider.notifier));
        } finally {
          using.close();
        }
      });

  await change((marks) async {
    final now = await container.read(provider.future);
    final isReviewed = !files.every(now.contains);
    final before = await marks.setAll(files, isReviewed: isReviewed);
    final count = files.length == 1 ? '1 file' : '${files.length} files';
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            '$count marked as ${isReviewed ? 'reviewed' : 'not reviewed'}.',
          ),
          // Someone with a screen reader needs time to get there.
          duration: Duration(seconds: needsTime ? 20 : 5),
          persist: false,
          action: SnackBarAction(
            label: 'Undo',
            textColor: AppColors.beak,
            onPressed: () =>
                unawaited(change((marks) => marks.restore(files, before))),
          ),
        ),
      );
  });
}

Future<void> _orTell(
  ScaffoldMessengerState messenger,
  Future<void> Function() change,
) async {
  try {
    await change();
  } on Object {
    messenger.showSnackBar(
      const SnackBar(
        content: Text('The mark could not be saved on this phone.'),
      ),
    );
  }
}
