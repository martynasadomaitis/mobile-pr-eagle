import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pr_eagle/core/models.dart';
import 'package:pr_eagle/features/reviewed_files/reviewed_files.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../support/app.dart';

void main() {
  const id = (repository: 'acme-pay/api', number: 1);
  const key = 'reviewed/acme-pay/api/1';

  ChangedFile file(String path, [String fingerprint = '1']) => ChangedFile(
    path: path,
    change: FileChange.modified,
    fingerprint: fingerprint,
  );

  /// Reads the marks as the app would after a restart.
  Future<(ReviewedFiles, ReviewedMarks Function())> open() async {
    final container = ProviderContainer.test();
    container.listen(reviewedFilesProvider(id), (_, _) {});
    await container.read(reviewedFilesProvider(id).future);
    return (
      container.read(reviewedFilesProvider(id).notifier),
      () => container.read(reviewedFilesProvider(id)).requireValue,
    );
  }

  setUp(clearStorage);

  test('marks survive a restart, but not a change of the file', () async {
    final (files, marks) = await open();
    await files.toggle(file('a.ts'));
    await files.toggle(file('b.ts'));
    await files.toggle(file('b.ts'));
    expect(marks().contains(file('a.ts')), isTrue);
    expect(marks().contains(file('b.ts')), isFalse);

    final (again, later) = await open();
    expect(later().contains(file('a.ts')), isTrue);
    expect(later().contains(file('a.ts', '2')), isFalse);
    await again.toggle(file('a.ts', '2'));
    expect(later().contains(file('a.ts', '2')), isTrue);
  });

  test('quick taps on several files are all kept', () async {
    final (files, _) = await open();
    await Future.wait([
      for (var i = 0; i < 10; i++) files.toggle(file('$i.ts')),
    ]);
    final (_, later) = await open();
    for (var i = 0; i < 10; i++) {
      expect(later().contains(file('$i.ts')), isTrue);
    }
  });

  test('a full phone keeps earlier marks and reports the new one', () async {
    final storage = clearStorage();
    final (files, _) = await open();
    await files.toggle(file('a.ts'));
    storage.isFull = true;
    final (again, later) = await open();
    expect(later().contains(file('a.ts')), isTrue);
    await expectLater(again.toggle(file('b.ts')), throwsException);
    await again.future;
    expect(later().contains(file('a.ts')), isTrue);
    expect(later().contains(file('b.ts')), isFalse);
  });

  test('unreadable marks count as none', () async {
    await SharedPreferencesAsync().setString(key, '{"files": 5');
    final (_, marks) = await open();
    expect(marks().contains(file('a.ts')), isFalse);
  });

  test('marks are deleted 90 days after the last visit', () async {
    final storage = SharedPreferencesAsync();
    await storage.setString('other', 'kept');
    final (files, _) = await open();
    await files.toggle(file('a.ts'));
    final now = DateTime.now();
    await ReviewedFiles.deleteOld(now: now.add(const Duration(days: 89)));
    expect(await storage.getKeys(), {key, 'other'});
    await ReviewedFiles.deleteOld(now: now.add(const Duration(days: 91)));
    expect(await storage.getKeys(), {'other'});
  });
}
