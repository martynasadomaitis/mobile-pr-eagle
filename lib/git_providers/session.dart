import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'account.dart';
import 'bitbucket/bitbucket_api.dart';

/// Where the app gets its pull requests from.
@immutable
class Session {
  const Session({this.accounts = const Accounts(), this.isDemo = false});

  final Accounts accounts;

  /// Whether to show made-up pull requests.
  final bool isDemo;

  /// The one in use. Also set when its token has expired.
  Account? get account => accounts.current;

  bool get isSignedIn => isDemo || (account?.token.isNotEmpty ?? false);

  bool get needsRepositories =>
      !isDemo && (account?.repositories.isEmpty ?? true);
}

/// What the phone had stored when the app started.
final storedAccountsProvider = Provider((_) => const Accounts());

/// Tests replace it.
final httpClientProvider = Provider((ref) {
  final client = createHttpClient();
  ref.onDispose(client.close);
  return client;
});

final sessionProvider = NotifierProvider<SessionNotifier, Session>(
  SessionNotifier.new,
);

/// The id of the signed-in user, also while their token has expired.
final userIdProvider = Provider(
  (ref) =>
      ref.watch(sessionProvider.select((session) => session.account?.personId)),
);

/// What the signed-in user has written and not sent. Everybody has their own, so
/// it is there again after switching accounts, and nobody else finds it.
final unsentProvider = Provider(
  (ref) => ref.watch(_unsentOfProvider(ref.watch(userIdProvider))),
);

final _unsentOfProvider = Provider.family<Unsent, String?>((_, _) => Unsent());

/// Kept while the app runs, until the user signs out.
class Unsent {
  final _parts = <Object, Object>{};

  /// What was kept as [key] before, or else a new one.
  T keep<T extends Object>(Object key, T Function() create) =>
      _parts.putIfAbsent(key, create) as T;
}

/// The connection of the signed-in user. Without one, every request fails as
/// signed out.
final bitbucketApiProvider = Provider((ref) {
  final (email, token) = ref.watch(
    sessionProvider.select(
      (session) => (session.account?.email ?? '', session.account?.token ?? ''),
    ),
  );
  final session = ref.watch(sessionProvider.notifier);
  return BitbucketApi(
    ref.watch(httpClientProvider),
    email: email,
    token: token,
    onSignedOut: () => session.expire(token),
  );
});

class SessionNotifier extends Notifier<Session> {
  static const _storage = AccountStorage();

  /// Completes when everything before is stored, so that no older version is
  /// stored last.
  Future<void> _stored = Future.value();

  @override
  Session build() => Session(accounts: ref.watch(storedAccountsProvider));

  /// Whose token this is. Throws when Bitbucket does not accept it.
  Future<Account> check({required String email, required String token}) async {
    final api = BitbucketApi(
      ref.read(httpClientProvider),
      email: email,
      token: token,
    );
    final user = await api.object(
      BitbucketApi.url(['user'], {'fields': 'uuid,display_name'}),
    );
    return Account(
      email: email,
      token: token,
      personId: user['uuid'] as String,
      name: user['display_name'] as String,
    );
  }

  /// Adds a checked account and uses it. A known one keeps its repositories.
  Future<void> signIn(Account account) => _change(
    (accounts) => accounts
        .put(
          account.copyWith(
            repositories: accounts.of(account.personId)?.repositories,
          ),
        )
        .use(account.personId),
  );

  Future<void> follow(List<String> repositories) {
    final personId = state.accounts.currentId;
    return _change((accounts) {
      final account = accounts.of(personId);
      return account == null
          ? accounts
          : accounts.put(account.copyWith(repositories: repositories));
    });
  }

  /// Uses another account that has been added.
  void switchTo(String personId) {
    state = Session(accounts: state.accounts.use(personId));
    // If this fails, the next start uses the one before.
    _store();
  }

  /// Forgets a token that Bitbucket did not accept. If it was the one in use,
  /// this returns to the sign-in screen.
  void expire(String token) {
    if (token.isEmpty) return;
    // The answer to an old request must not end a new session.
    final account = state.accounts.all
        .where((each) => each.token == token)
        .firstOrNull;
    if (account == null) return;
    state = Session(
      accounts: state.accounts.put(account.copyWith(token: '')),
      isDemo: state.isDemo,
    );
    // If this fails, the next start finds out again.
    _store();
  }

  /// Deletes an account and its unsent texts from this phone. Throws when the
  /// token could not be deleted. The user is then still signed in.
  Future<void> signOut(String personId) async {
    await _change((accounts) => accounts.without(personId));
    ref.invalidate(_unsentOfProvider(personId));
  }

  /// Applies when it is stored.
  Future<void> _change(Accounts Function(Accounts accounts) change) {
    final done = _stored.then((_) async {
      await _storage.write(change(state.accounts));
      // A token can have expired meanwhile.
      state = Session(accounts: change(state.accounts));
    });
    _stored = done.onError((_, _) {});
    return done;
  }

  void _store() => _stored = _stored
      .then((_) => _storage.write(state.accounts))
      .onError((_, _) {});

  void useDemo() => state = Session(accounts: state.accounts, isDemo: true);

  void leaveDemo() => state = Session(accounts: state.accounts);
}

/// The workspaces that the user of a connection belongs to, by their short
/// names. Asking per connection keeps those of another account from showing
/// while these load.
final workspacesProvider = FutureProvider.autoDispose
    .family<List<String>, BitbucketApi>(
      (_, api) async => [
        for (final each in await api.list(
          BitbucketApi.url(
            ['user', 'workspaces'],
            {'pagelen': '100', 'fields': 'next,values.workspace.slug'},
          ),
        ))
          (each['workspace'] as Json)['slug'] as String,
      ]..sort(),
    );

/// The repositories of a workspace that the user of a connection can see, with
/// the last changed one first.
final repositoriesProvider = FutureProvider.autoDispose
    .family<List<String>, ({BitbucketApi api, String workspace})>(
      (_, from) async => [
        for (final each in await from.api.list(
          BitbucketApi.url(
            ['repositories', from.workspace],
            {
              'pagelen': '100',
              'sort': '-updated_on',
              'fields': 'next,values.full_name',
            },
          ),
        ))
          each['full_name'] as String,
      ],
    );
