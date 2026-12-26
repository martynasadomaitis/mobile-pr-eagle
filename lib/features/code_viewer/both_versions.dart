import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/widgets/load_error.dart';
import '../../core/models.dart';
import '../../git_providers/git_provider.dart';
import '../../git_providers/providers.dart';
import 'file_versions.dart';
import 'size_comparison.dart';

/// Loads a file before and after the change with [provider], to show both.
class BothVersions<T> extends ConsumerWidget {
  const BothVersions(
    this.version,
    this.provider, {
    super.key,
    required this.whenTooLarge,
    required this.builder,
  });

  final FileVersion version;
  final FutureProvider<T> Function(FileOnSide file) provider;

  /// What to say above the sizes, when only these can show.
  final String whenTooLarge;

  /// Gets only the versions that exist.
  final Widget Function(BuildContext context, Map<FileSide, T> versions)
  builder;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final loaded = {
      for (final side in FileSide.values)
        if (version.file.hasVersion(side))
          side: ref.watch(provider((version: version, side: side))),
    };
    for (final each in loaded.values) {
      if (each.error case GitException(failure: GitFailure.tooLarge)) {
        return SizeComparison(version, reason: whenTooLarge);
      }
      if (each.hasFailed) {
        return LoadError(
          error: each.error!,
          onRetry: () => loadVersionsAgain(ref, version, provider),
        );
      }
    }
    if (!loaded.values.every((each) => each.hasValue)) {
      return const Center(child: CircularProgressIndicator());
    }
    return builder(context, {
      for (final MapEntry(key: side, :value) in loaded.entries)
        side: value.requireValue,
    });
  }
}
