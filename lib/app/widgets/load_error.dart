import 'package:flutter/material.dart';

import '../../git_providers/git_provider.dart';
import '../theme.dart';

/// What to tell the user about an error from a [GitProvider].
String errorMessage(Object error) => error is GitException
    ? error.failure.message
    : 'Something went wrong. Try again.';

/// Fills a screen that could not load.
class LoadError extends StatelessWidget {
  const LoadError({super.key, required this.error, required this.onRetry});

  final Object error;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Center(
    child: SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        children: [
          const Icon(Icons.cloud_off, size: 36, color: AppColors.mutedInk),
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
