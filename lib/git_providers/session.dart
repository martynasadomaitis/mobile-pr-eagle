import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'account.dart';
import 'bitbucket/bitbucket_api.dart';

/// Where the app gets its pull requests from.
@immutable
class Session {
  const Session({this.account, this.isDemo = false});

  /// Also set when its token has expired.
  final Account? account;

  /// Whether to show made-up pull requests.
  final bool isDemo;

  bool get isSignedIn => isDemo || (account?.token.isNotEmpty ?? false);

  bool get needsRepositories =>
      !isDemo && (account?.repositories.isEmpty ?? true);
}

/// What the phone had stored when the app started.
final storedAccountProvider = Provider<Account?>((_) => null);

/// Tests replace it.
final httpClientProvider = Provider((ref) {
  final client = createHttpClient();
  ref.onDispose(client.close);
  return client;
});

final sessionProvider = NotifierProvider<SessionNotifier, Session>(
  SessionNotifier.new,
);

/// The id of the signed-in user, also while their token has expired. What a
/// user is writing depends on it, so that nobody else finds it.
final userIdProvider = Provider(
  (ref) =>
      ref.watch(sessionProvider.select((session) => session.account?.personId)),
);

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

  @override
  Session build() => Session(account: ref.watch(storedAccountProvider));

  /// Throws when Bitbucket does not accept the token.
  Future<void> signIn({required String email, required String token}) async {
    final api = BitbucketApi(
      ref.read(httpClientProvider),
      email: email,
      token: token,
    );
    final user = await api.object(
      BitbucketApi.url(['user'], {'fields': 'uuid,display_name'}),
    );
    final personId = user['uuid'] as String;
    final before = state.account;
    await _use(
      Account(
        email: email,
        token: token,
        personId: personId,
        name: user['display_name'] as String,
        repositories: before?.personId == personId
            ? before!.repositories
            : const [],
      ),
    );
  }

  Future<void> follow(List<String> repositories) =>
      _use(state.account!.copyWith(repositories: repositories));

  Future<void> _use(Account account) async {
    await _storage.write(account);
    state = Session(account: account);
  }

  /// Returns to the sign-in screen after Bitbucket did not accept [token].
  void expire(String token) {
    final account = state.account;
    // The answer to an old request must not end a new session.
    if (account == null || account.token != token) return;
    final expired = account.copyWith(token: '');
    state = Session(account: expired);
    // If this fails, the next start finds out again.
    unawaited(_storage.write(expired).onError((_, _) {}));
  }

  /// Throws when the token could not be deleted. The user is then still signed
  /// in.
  Future<void> signOut() async {
    await _storage.delete();
    state = const Session();
  }

  void useDemo() => state = Session(account: state.account, isDemo: true);

  void leaveDemo() => state = Session(account: state.account);
}

/// The workspaces that the signed-in user belongs to, by their short names.
final workspacesProvider = FutureProvider.autoDispose<List<String>>((
  ref,
) async {
  final api = ref.watch(bitbucketApiProvider);
  return [
    for (final each in await api.list(
      BitbucketApi.url(
        ['user', 'workspaces'],
        {'pagelen': '100', 'fields': 'next,values.workspace.slug'},
      ),
    ))
      (each['workspace'] as Json)['slug'] as String,
  ]..sort();
});

/// The repositories of a workspace that the user can see, with the last changed
/// one first.
final repositoriesProvider = FutureProvider.autoDispose
    .family<List<String>, String>((ref, workspace) async {
      final api = ref.watch(bitbucketApiProvider);
      return [
        for (final each in await api.list(
          BitbucketApi.url(
            ['repositories', workspace],
            {
              'pagelen': '100',
              'sort': '-updated_on',
              'fields': 'next,values.full_name',
            },
          ),
        ))
          each['full_name'] as String,
      ];
    });
