import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pr_eagle/features/code_viewer/viewer_settings.dart';

import '../../support/app.dart';

void main() {
  setUp(clearStorage);

  /// Reads the settings as the app would after a restart.
  Future<ProviderContainer> open() async {
    final container = ProviderContainer.test()
      ..read(showsAllLinesProvider)
      ..read(splitProvider)
      ..read(zoomProvider);
    await pumpEventQueue();
    return container;
  }

  test('choices survive a restart', () async {
    final first = await open();
    expect(first.read(showsAllLinesProvider), isFalse);
    expect(first.read(splitProvider), 0.5);
    expect(first.read(zoomProvider), 1);
    await first.read(showsAllLinesProvider.notifier).choose(true);
    await first.read(splitProvider.notifier).choose(0.3);
    await first.read(zoomProvider.notifier).choose(1.4);

    final second = await open();
    expect(second.read(showsAllLinesProvider), isTrue);
    expect(second.read(splitProvider), 0.3);
    expect(second.read(zoomProvider), 1.4);
  });

  test('a choice made while loading is kept', () async {
    await (await open()).read(splitProvider.notifier).choose(0.3);
    final container = ProviderContainer.test();
    await container.read(splitProvider.notifier).choose(0.7);
    await pumpEventQueue();
    expect(container.read(splitProvider), 0.7);
  });

  test('a phone that cannot store anything is fine', () async {
    storage
      ..isBroken = true
      ..isFull = true;
    final container = await open();
    await container.read(showsAllLinesProvider.notifier).choose(true);
    expect(container.read(showsAllLinesProvider), isTrue);
  });
}
