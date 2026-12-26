import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme.dart';
import '../../app/widgets/load_error.dart';
import '../../core/file_size.dart';
import '../../core/models.dart';
import '../../git_providers/providers.dart';
import 'file_versions.dart';

/// What to show for a file whose content cannot show: how its size has changed.
class SizeComparison extends ConsumerWidget {
  const SizeComparison(
    this.version, {
    super.key,
    this.reason = 'This is not a text file.',
  });

  final FileVersion version;

  /// Why only the size shows.
  final String reason;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sizes = {
      for (final side in FileSide.values)
        if (version.file.hasVersion(side))
          side: ref.watch(fileSizeProvider((version: version, side: side))),
    };
    final old = sizes[FileSide.old]?.value, now = sizes[FileSide.now]?.value;
    final error = sizes.values.where((size) => size.hasFailed).firstOrNull;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 88),
        child: Column(
          children: [
            Text(
              reason,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 16, color: context.colors.mutedInk),
            ),
            const SizedBox(height: 20),
            if (error != null) ...[
              Text(
                'Its size could not load. ${errorMessage(error.error!)}',
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 15, height: 1.4),
              ),
              const SizedBox(height: 12),
              FilledButton(
                onPressed: () => loadVersionsAgain(
                  ref,
                  version,
                  (file) => fileSizeProvider(file),
                ),
                child: const Text('Try again'),
              ),
            ] else if (sizes.values.every((size) => size.hasValue))
              Table(
                defaultColumnWidth: const IntrinsicColumnWidth(),
                children: [
                  if (old != null) _row('Old size', fileSizeLabel(old)),
                  if (now != null) _row('New size', fileSizeLabel(now)),
                  if (old != null && now != null)
                    _row('Change', sizeChangeLabel(old, now), isBold: true),
                ],
              )
            else
              const CircularProgressIndicator(),
          ],
        ),
      ),
    );
  }

  static TableRow _row(String label, String size, {bool isBold = false}) {
    Widget cell(String text, TextAlign align) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      child: Text(
        text,
        textAlign: align,
        style: TextStyle(
          fontSize: 16,
          fontWeight: isBold ? FontWeight.w600 : FontWeight.w400,
        ),
      ),
    );
    return TableRow(
      children: [cell(label, TextAlign.start), cell(size, TextAlign.end)],
    );
  }
}
