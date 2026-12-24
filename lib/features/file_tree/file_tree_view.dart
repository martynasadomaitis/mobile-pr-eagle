import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme.dart';
import '../../app/widgets/change_counts.dart';
import '../../app/widgets/load_error.dart';
import '../../core/models.dart';
import '../../git_providers/providers.dart';
import '../reviewed_files/reviewed_files.dart';
import 'file_tree.dart';

/// The changed files of a pull request, with search and reviewed checkboxes.
class FileTreeView extends ConsumerStatefulWidget {
  const FileTreeView(this.id, {super.key});

  final PullRequestId id;

  @override
  ConsumerState<FileTreeView> createState() => _FileTreeViewState();
}

class _FileTreeViewState extends ConsumerState<FileTreeView> {
  final _collapsed = <String>{};
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final provider = changedFilesProvider(widget.id);
    final loaded = ref.watch(provider);
    final files = loaded.value;
    if (files == null) {
      return loaded.hasFailed
          ? LoadError(
              error: loaded.error!,
              onRetry: () => ref.invalidate(provider),
            )
          : const Center(child: CircularProgressIndicator());
    }
    final marks = reviewedFilesProvider(widget.id);
    final loadedMarks = ref.watch(marks);
    // Null until loaded. A tap before that could remove a mark not shown yet.
    final reviewed = loadedMarks.value;
    final reviewedCount = reviewed == null
        ? 0
        : files.where(reviewed.contains).length;
    final query = _query.trim().toLowerCase();
    final rows = query.isEmpty
        ? buildFileTree(files, collapsed: _collapsed)
        : [
            for (final row in buildFileTree(files))
              if (row is FileRow && _matches(row.file, query)) row,
          ];
    // Rows grow with the text size chosen on the phone.
    final rowHeight = math.max(
      28.0,
      MediaQuery.textScalerOf(context).scale(14) * 1.6,
    );
    return Column(
      children: [
        _Summary(
          files: files,
          reviewed: loadedMarks.hasFailed && reviewed == null
              ? 'Marks not loaded'
              : '$reviewedCount of ${files.length} reviewed',
          onQuery: (query) => setState(() => _query = query),
        ),
        Expanded(
          child: RefreshIndicator(
            onRefresh: () => refreshOrTell(context, () {
              if (loadedMarks.hasFailed) ref.invalidate(marks);
              return ref.refresh(provider.future);
            }),
            child: ListView.builder(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: EdgeInsets.only(
                top: 4,
                bottom: 16 + MediaQuery.paddingOf(context).bottom,
              ),
              itemExtent: rowHeight,
              itemCount: math.max(1, rows.length),
              itemBuilder: (_, i) {
                if (rows.isEmpty) {
                  return Center(
                    child: Text(
                      query.isEmpty ? 'No changed files.' : 'No files match.',
                    ),
                  );
                }
                return switch (rows[i]) {
                  final FolderRow row => _FolderTile(
                    row,
                    isOpen: !_collapsed.contains(row.path),
                    onTap: () => setState(() {
                      if (!_collapsed.remove(row.path)) {
                        _collapsed.add(row.path);
                      }
                    }),
                  ),
                  final FileRow row => _FileTile(
                    row.file,
                    // Matches appear as a flat list.
                    depth: query.isEmpty ? row.depth : 0,
                    showFolder: query.isNotEmpty,
                    isReviewed: reviewed?.contains(row.file) ?? false,
                    onReviewed: reviewed == null
                        ? null
                        : () => _toggleReviewed(row.file),
                  ),
                };
              },
            ),
          ),
        ),
      ],
    );
  }

  Future<void> _toggleReviewed(ChangedFile file) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(reviewedFilesProvider(widget.id).notifier).toggle(file);
    } on Object {
      messenger.showSnackBar(
        const SnackBar(
          content: Text('The mark could not be saved on this phone.'),
        ),
      );
    }
  }

  bool _matches(ChangedFile file, String query) =>
      file.path.toLowerCase().contains(query) ||
      (file.oldPath?.toLowerCase().contains(query) ?? false);
}

class _Summary extends StatelessWidget {
  const _Summary({
    required this.files,
    required this.reviewed,
    required this.onQuery,
  });

  final List<ChangedFile> files;

  /// How many files are reviewed, in words.
  final String reviewed;
  final ValueChanged<String> onQuery;

  @override
  Widget build(BuildContext context) {
    const border = OutlineInputBorder(
      borderRadius: BorderRadius.all(Radius.circular(10)),
      borderSide: BorderSide(color: AppColors.outline),
    );
    return ColoredBox(
      color: AppColors.ground,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        child: Row(
          spacing: 12,
          children: [
            Expanded(
              child: TextField(
                onChanged: onQuery,
                textInputAction: TextInputAction.search,
                style: const TextStyle(fontSize: 16),
                decoration: const InputDecoration(
                  isDense: true,
                  filled: true,
                  fillColor: AppColors.surface,
                  hintText: 'Find a file',
                  prefixIcon: Icon(Icons.search, size: 18),
                  prefixIconConstraints: BoxConstraints(minWidth: 36),
                  contentPadding: EdgeInsets.symmetric(vertical: 8),
                  border: border,
                  enabledBorder: border,
                ),
              ),
            ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(reviewed, style: const TextStyle(fontSize: 13)),
                ChangeCounts(totalLines(files)),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Space to the left of a row. Very deep folders stop moving to the right, so
/// that names stay readable.
double _indent(int depth) => 14 + math.min(depth, 8) * 14;

class _FolderTile extends StatelessWidget {
  const _FolderTile(this.row, {required this.isOpen, required this.onTap});

  final FolderRow row;
  final bool isOpen;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    expanded: isOpen,
    child: InkWell(
      onTap: onTap,
      child: Padding(
        padding: EdgeInsets.only(left: _indent(row.depth), right: 14),
        child: Row(
          spacing: 4,
          children: [
            Icon(
              isOpen ? Icons.expand_more : Icons.chevron_right,
              size: 15,
              color: AppColors.mutedInk,
            ),
            const Icon(Icons.folder, size: 15, color: AppColors.outline),
            Expanded(
              child: Text(
                row.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class _FileTile extends StatelessWidget {
  const _FileTile(
    this.file, {
    required this.depth,
    required this.showFolder,
    required this.isReviewed,
    required this.onReviewed,
  });

  final ChangedFile file;
  final int depth;
  final bool showFolder;
  final bool isReviewed;
  final VoidCallback? onReviewed;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.only(left: _indent(depth) + 4, right: 4),
    child: Row(
      children: [
        Expanded(
          child: MergeSemantics(
            child: Row(
              spacing: 7,
              children: [
                _ChangeBadge(file.change),
                Expanded(child: _name()),
                // Shrinks when it would leave no room for the name.
                ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: MediaQuery.sizeOf(context).width * 0.4,
                  ),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Row(
                      spacing: 7,
                      children: [
                        if (file.commentCount > 0)
                          CommentCount(file.commentCount),
                        if (file.isBinary)
                          const Text(
                            'binary',
                            style: TextStyle(
                              fontSize: 12,
                              color: AppColors.mutedInk,
                            ),
                          )
                        else
                          ChangeCounts(file.lines),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        SizedBox(
          width: 40,
          child: Checkbox(
            value: isReviewed,
            onChanged: onReviewed == null ? null : (_) => onReviewed!(),
            semanticLabel: 'Reviewed ${file.name}',
            activeColor: AppColors.ink,
            materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
            visualDensity: VisualDensity.compact,
          ),
        ),
      ],
    ),
  );

  Widget _name() {
    final folder = file.path.split('/')..removeLast();
    final note = [
      if (showFolder && folder.isNotEmpty) folder.join('/'),
      if (file.oldPath case final old?) 'was $old',
    ].join(' · ');
    return Text.rich(
      TextSpan(
        children: [
          TextSpan(
            text: file.name,
            style: TextStyle(
              color: isReviewed ? AppColors.mutedInk : AppColors.ink,
              decoration: file.change == FileChange.deleted
                  ? TextDecoration.lineThrough
                  : null,
            ),
          ),
          if (note.isNotEmpty)
            TextSpan(
              text: '  $note',
              style: const TextStyle(fontSize: 12, color: AppColors.mutedInk),
            ),
        ],
      ),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: const TextStyle(fontSize: 14),
    );
  }
}

class _ChangeBadge extends StatelessWidget {
  const _ChangeBadge(this.change);

  final FileChange change;

  @override
  Widget build(BuildContext context) {
    final (letter, label, ground, ink) = switch (change) {
      FileChange.added => (
        'A',
        'Added',
        AppColors.addedGround,
        AppColors.added,
      ),
      FileChange.modified => (
        'M',
        'Modified',
        const Color(0xFFFFE9B8),
        const Color(0xFF6B4300),
      ),
      FileChange.deleted => (
        'D',
        'Deleted',
        AppColors.removedGround,
        AppColors.removed,
      ),
      FileChange.renamed => (
        'R',
        'Renamed',
        const Color(0xFFDCE9F7),
        AppColors.link,
      ),
    };
    return Container(
      width: 16,
      height: 16,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: ground,
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        letter,
        semanticsLabel: label,
        textScaler: TextScaler.noScaling,
        style: TextStyle(
          fontFamily: AppFonts.code,
          fontSize: 11,
          height: 1,
          fontWeight: FontWeight.w700,
          color: ink,
        ),
      ),
    );
  }
}
