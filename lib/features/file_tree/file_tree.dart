import '../../core/models.dart';

/// One row of the changed file tree.
sealed class TreeRow {
  const TreeRow(this.depth);

  final int depth;
}

class FolderRow extends TreeRow {
  const FolderRow(
    super.depth, {
    required this.path,
    required this.name,
    required this.files,
  });

  final String path;

  /// Several folder names when each holds nothing but the next one.
  final String name;

  /// Everything in it, also in the folders inside.
  final List<ChangedFile> files;
}

class FileRow extends TreeRow {
  const FileRow(super.depth, this.file);

  final ChangedFile file;
}

class _Folder {
  final folders = <String, _Folder>{};
  final files = <ChangedFile>[];

  Iterable<ChangedFile> get allFiles =>
      folders.values.expand((folder) => folder.allFiles).followedBy(files);
}

/// The rows of a tree with [files], leaving out what is inside [collapsed]
/// folders. Folders come before files, and both are in alphabetical order.
List<TreeRow> buildFileTree(
  List<ChangedFile> files, {
  Set<String> collapsed = const {},
}) {
  final root = _Folder();
  for (final file in files) {
    var folder = root;
    for (final name in file.path.split('/')..removeLast()) {
      folder = folder.folders.putIfAbsent(name, _Folder.new);
    }
    folder.files.add(file);
  }

  final rows = <TreeRow>[];
  void add(_Folder folder, String parent, int depth) {
    for (var MapEntry(key: name, value: child) in _sorted(
      folder.folders.entries,
      (entry) => entry.key,
    )) {
      while (child.files.isEmpty && child.folders.length == 1) {
        final MapEntry(:key, :value) = child.folders.entries.single;
        name = '$name/$key';
        child = value;
      }
      final path = '$parent$name';
      rows.add(
        FolderRow(
          depth,
          path: path,
          name: name,
          files: child.allFiles.toList(),
        ),
      );
      if (!collapsed.contains(path)) add(child, '$path/', depth + 1);
    }
    for (final file in _sorted(folder.files, (file) => file.name)) {
      rows.add(FileRow(depth, file));
    }
  }

  add(root, '', 0);
  return rows;
}

List<T> _sorted<T>(Iterable<T> items, String Function(T) nameOf) =>
    items.toList()..sort((a, b) {
      final nameA = nameOf(a), nameB = nameOf(b);
      final order = nameA.toLowerCase().compareTo(nameB.toLowerCase());
      return order != 0 ? order : nameA.compareTo(nameB);
    });
