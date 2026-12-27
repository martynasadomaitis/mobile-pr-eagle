import 'package:flutter_test/flutter_test.dart';
import 'package:pr_eagle/core/models.dart';
import 'package:pr_eagle/features/file_tree/file_tree.dart';

void main() {
  List<String> rows(List<String> paths, {Set<String> collapsed = const {}}) => [
    for (final row in buildFileTree([
      for (final path in paths)
        ChangedFile(path: path, change: FileChange.modified, fingerprint: ''),
    ], collapsed: collapsed))
      '${'  ' * row.depth}${switch (row) {
        FolderRow(:final name) => '$name/',
        FileRow(:final file) => file.name,
      }}',
  ];

  test('puts folders first and joins folders that hold only a folder', () {
    expect(
      rows([
        'README.md',
        'test/webhooks/deliver.test.ts',
        'src/webhooks/types.ts',
        'src/webhooks/Backoff.ts',
        'src/config/webhooks.ts',
        'src/index.ts',
      ]),
      [
        'src/',
        '  config/',
        '    webhooks.ts',
        '  webhooks/',
        '    Backoff.ts',
        '    types.ts',
        '  index.ts',
        'test/webhooks/',
        '  deliver.test.ts',
        'README.md',
      ],
    );
  });

  test('a folder knows every file in it', () {
    final folders = {
      for (final row in buildFileTree(
        [
          for (final path in ['a/x/1.ts', 'a/y/z/2.ts', 'a/3.ts', 'b/4.ts'])
            ChangedFile(
              path: path,
              change: FileChange.modified,
              fingerprint: '',
            ),
        ],
        collapsed: {'a/x'},
      ))
        if (row is FolderRow)
          row.path: {for (final file in row.files) file.name},
    };
    expect(folders, {
      'a': {'1.ts', '2.ts', '3.ts'},
      'a/x': {'1.ts'},
      'a/y/z': {'2.ts'},
      'b': {'4.ts'},
    });
  });

  test('hides what is inside a collapsed folder', () {
    const paths = ['a/x/1.ts', 'a/y/2.ts', 'b/x/3.ts'];
    expect(rows(paths, collapsed: {'a/x', 'b/x'}), [
      'a/',
      '  x/',
      '  y/',
      '    2.ts',
      'b/x/',
    ]);
    expect(rows(paths, collapsed: {'a'}), ['a/', 'b/x/', '  3.ts']);
  });
}
