import 'package:flutter/material.dart';

import '../../git_providers/git_provider.dart';
import '../theme.dart';

/// What to tell the user about an error from a [GitProvider].
String errorMessage(Object error) =>
    error is GitException ? error.message : 'Something went wrong. Try again.';

/// Fills a screen that could not load.
class LoadError extends StatelessWidget {
  const LoadError({super.key, required this.error, required this.onRetry});

  final Object error;
  final VoidCallback onRetry;

  IconData get _icon => switch (error) {
    GitException(:final failure) => switch (failure) {
      GitFailure.offline => Icons.cloud_off,
      GitFailure.signedOut || GitFailure.noPermission => Icons.lock_outline,
      GitFailure.notFound => Icons.search_off,
      GitFailure.rateLimited => Icons.hourglass_empty,
      GitFailure.conflict ||
      GitFailure.refused ||
      GitFailure.tooLarge => Icons.error_outline,
    },
    _ => Icons.error_outline,
  };

  @override
  Widget build(BuildContext context) => Center(
    child: SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        children: [
          Icon(_icon, size: 36, color: context.colors.mutedInk),
          const SizedBox(height: 12),
          Text(
            errorMessage(error),
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 16, height: 1.4),
          ),
          const SizedBox(height: 16),
          FilledButton(onPressed: onRetry, child: const Text('Try again')),
        ],
      ),
    ),
  );
}

/// Why something that the user asked for was not done.
class ErrorText extends StatelessWidget {
  const ErrorText(this.error, {super.key});

  final Object error;

  @override
  Widget build(BuildContext context) => Semantics(
    // A screen reader reads it out.
    liveRegion: true,
    child: Text(
      errorMessage(error),
      style: TextStyle(fontSize: 14, color: context.colors.removed),
    ),
  );
}

/// Takes the place of a part of the screen that could not be drawn, because of
/// a mistake in the app.
class BrokenPart extends StatelessWidget {
  const BrokenPart({super.key});

  @override
  Widget build(BuildContext context) => const ColoredBox(
    color: Color(0xFF3A3530),
    child: Center(
      child: Text(
        'This part cannot be shown.',
        textDirection: TextDirection.ltr,
        style: TextStyle(
          fontFamily: AppFonts.ui,
          fontSize: 14,
          color: AppColors.onBar,
        ),
      ),
    ),
  );
}

/// Loads again and waits for the result. An error shows as a message at the
/// bottom, because the old content stays on screen.
Future<void> refreshOrTell(
  BuildContext context,
  Future<Object?> Function() load,
) async {
  final messenger = ScaffoldMessenger.of(context);
  final screen = Scaffold.of(context);
  try {
    await load();
  } on Object catch (error) {
    // Leaving the screen can end its requests, which is not worth a message.
    if (!screen.mounted) return;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(errorMessage(error))));
  }
}
