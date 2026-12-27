import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// What was stored on this phone when the app started, by key.
final storedChoicesProvider = Provider<Map<String, Object?>>((_) => const {});

/// The stored choices. The app waits for them before it draws anything, so that
/// it does not start with one thing and change to another.
Future<Map<String, Object?>> readStoredChoices() async {
  try {
    return await SharedPreferencesAsync().getAll(
      allowList: {for (final key in StoredChoiceKey.values) key.name},
    );
  } on Object {
    return const {};
  }
}

/// Renaming one forgets its choice on every phone.
enum StoredChoiceKey { theme, pullRequestTab }

/// A choice between a few [values] that is kept on this phone and applies from
/// the first screen on. When the phone cannot store it, it lasts until the app
/// closes.
class StoredChoice<T extends Enum> extends Notifier<T> {
  StoredChoice(this._key, this._values, this._initial);

  final StoredChoiceKey _key;
  final List<T> _values;
  final T _initial;

  @override
  T build() =>
      _values.asNameMap()[ref.watch(storedChoicesProvider)[_key.name]] ??
      _initial;

  Future<void> choose(T value) async {
    state = value;
    try {
      await SharedPreferencesAsync().setString(_key.name, value.name);
    } on Object {
      // Still applies until the app closes.
    }
  }
}
