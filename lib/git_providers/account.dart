import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// The Git sites that the app can use.
enum GitSite {
  bitbucket('Bitbucket', groupName: 'Workspace'),
  github('GitHub', groupName: 'Owner');

  const GitSite(this.label, {required this.groupName});

  final String label;

  /// What the site calls whoever has repositories.
  final String groupName;
}

/// Somebody who has signed in, and what they follow.
@immutable
class Account {
  const Account({
    this.site = GitSite.bitbucket,
    required this.login,
    required this.token,
    required this.personId,
    required this.name,
    this.repositories = const [],
  });

  final GitSite site;

  /// How the user knows this account: their email for Bitbucket, and their user
  /// name for GitHub.
  final String login;

  /// Empty when the site no longer accepts it. The rest is kept for signing in
  /// again.
  final String token;

  /// Different for every account of every site.
  final String personId;
  final String name;

  /// With their workspace, such as `acme-pay/billing-api`. All are in the same
  /// one.
  final List<String> repositories;

  String? get workspace => repositories.firstOrNull?.split('/').first;

  Account copyWith({String? token, List<String>? repositories}) => Account(
    site: site,
    login: login,
    token: token ?? this.token,
    personId: personId,
    name: name,
    repositories: repositories ?? this.repositories,
  );
}

/// Everybody who has signed in on this phone, and whose account is in use.
@immutable
class Accounts {
  const Accounts([this.all = const [], this.currentId]);

  /// In the order they were added. Each person is there once.
  final List<Account> all;

  /// The [Account.personId] of the one in use.
  final String? currentId;

  Account? get current => of(currentId);
  List<Account> get others => [
    for (final each in all)
      if (each.personId != currentId) each,
  ];

  Account? of(String? personId) =>
      all.where((each) => each.personId == personId).firstOrNull;

  /// With [account] added, or in place of what was known about that person.
  Accounts put(Account account) => Accounts([
    for (final each in all) each.personId == account.personId ? account : each,
    if (of(account.personId) == null) account,
  ], currentId);

  /// With another one in use, if there is such an account.
  Accounts use(String personId) =>
      of(personId) == null ? this : Accounts(all, personId);

  /// Without that account. Another one takes its place if it was in use, rather
  /// one that is still signed in.
  Accounts without(String personId) {
    final left = [
      for (final each in all)
        if (each.personId != personId) each,
    ];
    final next =
        left.where((each) => each.token.isNotEmpty).firstOrNull ??
        left.firstOrNull;
    return Accounts(left, currentId == personId ? next?.personId : currentId);
  }
}

/// Keeps the accounts encrypted on this phone.
class AccountStorage {
  const AccountStorage();

  static const _storage = FlutterSecureStorage(
    iOptions: IOSOptions(
      accessibility: KeychainAccessibility.first_unlock_this_device,
    ),
  );
  static const _key = 'account';

  /// Empty when nobody has signed in, or when it cannot be read, as on a new
  /// phone that got the data of an old one.
  Future<Accounts> read() async {
    try {
      final stored =
          jsonDecode((await _storage.read(key: _key))!) as Map<String, dynamic>;
      // Version 0.1.0 stored only one account.
      if (stored['accounts'] == null) {
        final account = _decode(stored);
        return Accounts([account], account.personId);
      }
      final {'accounts': List<dynamic> accounts, 'current': String current} =
          stored;
      return Accounts([
        for (final each in accounts) _decode(each as Map<String, dynamic>),
      ], current);
    } on Object {
      return const Accounts();
    }
  }

  static Account _decode(Map<String, dynamic> json) {
    // Added together with GitHub.
    final site = switch (json['site']) {
      null => GitSite.bitbucket,
      final String name => GitSite.values.byName(name),
      _ => throw const FormatException('Not a site'),
    };
    final {
      'email': String login,
      'token': String token,
      'personId': String personId,
      'name': String name,
      'repositories': List<dynamic> repositories,
    } = json;
    return Account(
      site: site,
      login: login,
      token: token,
      personId: personId,
      name: name,
      repositories: repositories.cast<String>().toList(),
    );
  }

  Future<void> write(Accounts accounts) => accounts.all.isEmpty
      ? _storage.delete(key: _key)
      : _storage.write(
          key: _key,
          value: jsonEncode({
            'current': accounts.currentId,
            'accounts': [
              for (final each in accounts.all)
                {
                  'site': each.site.name,
                  'email': each.login,
                  'token': each.token,
                  'personId': each.personId,
                  'name': each.name,
                  'repositories': each.repositories,
                },
            ],
          }),
        );
}
