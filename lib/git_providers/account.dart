import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Who is signed in, and what they follow.
@immutable
class Account {
  const Account({
    required this.email,
    required this.token,
    required this.personId,
    required this.name,
    this.repositories = const [],
  });

  final String email;

  /// Empty when Bitbucket no longer accepts it. The rest is kept for signing in
  /// again.
  final String token;
  final String personId;
  final String name;

  /// With their workspace, such as `acme-pay/billing-api`. All are in the same
  /// one.
  final List<String> repositories;

  String? get workspace => repositories.firstOrNull?.split('/').first;

  Account copyWith({String? token, List<String>? repositories}) => Account(
    email: email,
    token: token ?? this.token,
    personId: personId,
    name: name,
    repositories: repositories ?? this.repositories,
  );
}

/// Keeps the account encrypted on this phone.
class AccountStorage {
  const AccountStorage();

  static const _storage = FlutterSecureStorage(
    iOptions: IOSOptions(
      accessibility: KeychainAccessibility.first_unlock_this_device,
    ),
  );
  static const _key = 'account';

  /// Null when nobody has signed in, or when it cannot be read, as on a new
  /// phone that got the data of an old one.
  Future<Account?> read() async {
    try {
      final {
        'email': String email,
        'token': String token,
        'personId': String personId,
        'name': String name,
        'repositories': List<dynamic> repositories,
      } = jsonDecode((await _storage.read(key: _key))!) as Map<String, dynamic>;
      return Account(
        email: email,
        token: token,
        personId: personId,
        name: name,
        repositories: repositories.cast<String>().toList(),
      );
    } on Object {
      return null;
    }
  }

  Future<void> write(Account account) => _storage.write(
    key: _key,
    value: jsonEncode({
      'email': account.email,
      'token': account.token,
      'personId': account.personId,
      'name': account.name,
      'repositories': account.repositories,
    }),
  );

  Future<void> delete() => _storage.delete(key: _key);
}
