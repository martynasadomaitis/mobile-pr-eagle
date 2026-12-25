import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models.dart';
import 'reviewed_files.dart';

/// Marks a file as reviewed, or removes the mark. Tells the user when the
/// phone could not save it.
Future<void> toggleReviewed(
  BuildContext context,
  WidgetRef ref,
  PullRequestId id,
  ChangedFile file,
) async {
  final messenger = ScaffoldMessenger.of(context);
  try {
    await ref.read(reviewedFilesProvider(id).notifier).toggle(file);
  } on Object {
    messenger.showSnackBar(
      const SnackBar(
        content: Text('The mark could not be saved on this phone.'),
      ),
    );
  }
}
