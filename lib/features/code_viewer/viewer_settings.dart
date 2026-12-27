import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Whether the diffs show all unchanged lines too.
final showsAllLinesProvider = NotifierProvider<StoredSetting<bool>, bool>(
  () => StoredSetting('viewer/showsAllLines', false),
);

/// Whether long lines wrap where the code would scroll sideways otherwise.
final wrapsLinesProvider = NotifierProvider<StoredSetting<bool>, bool>(
  () => StoredSetting('viewer/wrapsLines', false),
);

/// The share of the width that the old code gets in side by side, and the old
/// document in its preview.
final splitProvider = NotifierProvider<StoredSetting<double>, double>(
  () => StoredSetting('viewer/split', 0.5),
);

/// The share of the screen that the old image gets above or beside the new one.
final imageSplitProvider = NotifierProvider<StoredSetting<double>, double>(
  () => StoredSetting('viewer/imageSplit', 0.5),
);

/// How large the code is, where 1 is 100%.
final zoomProvider = NotifierProvider<StoredSetting<double>, double>(
  () => StoredSetting('viewer/zoom', 1),
);

/// A choice that applies to every file and is kept on this phone. When the
/// phone cannot store it, it lasts until the app closes.
class StoredSetting<T extends Object> extends Notifier<T> {
  StoredSetting(this._key, this._initial);

  final String _key;
  final T _initial;
  final _storage = SharedPreferencesAsync();
  bool _isChosen = false;

  @override
  T build() {
    unawaited(_load());
    return _initial;
  }

  Future<void> _load() async {
    try {
      final stored = (await _storage.getAll(allowList: {_key}))[_key];
      // A choice made in the meantime is newer.
      if (stored is T && !_isChosen && ref.mounted) state = stored;
    } on Object {
      // The initial value is fine.
    }
  }

  Future<void> choose(T value) async {
    _isChosen = true;
    state = value;
    try {
      await switch (value) {
        final bool value => _storage.setBool(_key, value),
        final double value => _storage.setDouble(_key, value),
        _ => throw UnsupportedError('Cannot store $value'),
      };
    } on Exception {
      // Still applies until the app closes.
    }
  }
}
