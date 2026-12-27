import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/models.dart';

/// The files of a pull request that the user has marked as reviewed. Kept on
/// this phone only.
final reviewedFilesProvider = AsyncNotifierProvider.autoDispose
    .family<ReviewedFiles, ReviewedMarks, PullRequestId>(ReviewedFiles.new);

/// Fingerprints of reviewed files, by path. A file whose diff has changed since
/// has another fingerprint, and so counts as unreviewed again.
extension type const ReviewedMarks(Map<String, String> fingerprints) {
  bool contains(ChangedFile file) =>
      fingerprints[file.path] == file.fingerprint;
}

class ReviewedFiles extends AsyncNotifier<ReviewedMarks> {
  ReviewedFiles(this.id);

  final PullRequestId id;
  final _storage = SharedPreferencesAsync();

  static const _prefix = 'reviewed/';
  static const _keepFor = Duration(days: 90);

  String get _key => '$_prefix${id.repository}/${id.number}';

  @override
  Future<ReviewedMarks> build() async {
    final marks = _decode(await _storage.getString(_key)).marks;
    // Records when the pull request was last opened.
    try {
      if (marks.isNotEmpty) await _save(marks);
    } on Object {
      // The marks themselves are fine, and the date is updated next time.
    }
    return ReviewedMarks(marks);
  }

  /// Throws when the mark could not be saved.
  Future<void> toggle(ChangedFile file) =>
      _change([file], (file, marks) => !marks.contains(file));

  /// Marks all [files], or removes their marks. Returns the marks before that,
  /// for [restore]. Throws when it could not be saved.
  Future<ReviewedMarks> setAll(
    List<ChangedFile> files, {
    required bool isReviewed,
  }) => _change(files, (_, _) => isReviewed);

  /// Gives [files] the marks that they had [before].
  Future<void> restore(List<ChangedFile> files, ReviewedMarks before) =>
      _change(files, (file, _) => before.contains(file));

  Future<ReviewedMarks> _change(
    List<ChangedFile> files,
    bool Function(ChangedFile file, ReviewedMarks marks) isReviewed,
  ) async {
    await future;
    // Another file may have been marked while waiting.
    final marks = state.requireValue;
    final changed = {...marks.fingerprints};
    for (final file in files) {
      isReviewed(file, marks)
          ? changed[file.path] = file.fingerprint
          : changed.remove(file.path);
    }
    state = AsyncData(ReviewedMarks(changed));
    try {
      await _save(changed);
    } on Object {
      // Shows what is really stored.
      if (ref.mounted) ref.invalidateSelf();
      rethrow;
    }
    return marks;
  }

  Future<void> _save(Map<String, String> marks) => marks.isEmpty
      ? _storage.remove(_key)
      : _storage.setString(
          _key,
          jsonEncode({
            'openedOn': DateTime.now().toIso8601String(),
            'files': marks,
          }),
        );

  /// Deletes the marks of pull requests that have not been opened for 90 days.
  static Future<void> deleteOld({DateTime? now}) async {
    final storage = SharedPreferencesAsync();
    final oldest = (now ?? DateTime.now()).subtract(_keepFor);
    for (final key in await storage.getKeys()) {
      if (!key.startsWith(_prefix)) continue;
      final openedOn = _decode(await storage.getString(key)).openedOn;
      if (openedOn == null || openedOn.isBefore(oldest)) {
        await storage.remove(key);
      }
    }
  }

  static ({DateTime? openedOn, Map<String, String> marks}) _decode(
    String? stored,
  ) {
    try {
      final {'openedOn': String openedOn, 'files': Map<String, dynamic> files} =
          jsonDecode(stored!) as Map<String, dynamic>;
      return (
        openedOn: DateTime.parse(openedOn),
        marks: Map<String, String>.from(files),
      );
    } on Object {
      // Nothing stored, or nothing readable.
      return (openedOn: null, marks: {});
    }
  }
}
