import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_secure_storage_platform_interface/flutter_secure_storage_platform_interface.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pr_eagle/git_providers/account.dart';

import '../support/app.dart';

Account _account(String id, {String token = 'token'}) =>
    Account(login: '$id@example.com', token: token, personId: id, name: id);

void main() {
  const storage = AccountStorage();
  setUp(() => FlutterSecureStoragePlatform.instance = SafeStorage());

  List<String> ids(Accounts accounts) => [
    for (final each in accounts.all) each.personId,
  ];

  test('reads the account that version 0.1.0 stored', () async {
    await const FlutterSecureStorage().write(
      key: 'account',
      value: jsonEncode({
        'email': 'a@example.com',
        'token': 'secret',
        'personId': 'a',
        'name': 'A',
        'repositories': ['acme-pay/reports'],
      }),
    );
    final account = (await storage.read()).current!;
    expect((account.personId, account.token), ('a', 'secret'));
    expect(account.repositories, ['acme-pay/reports']);
  });

  test('reads accounts from before there was GitHub', () async {
    await const FlutterSecureStorage().write(
      key: 'account',
      value: jsonEncode({
        'current': 'b',
        'accounts': [
          for (final id in ['a', 'b'])
            {
              'email': '$id@example.com',
              'token': 'secret',
              'personId': id,
              'name': id,
              'repositories': ['acme-pay/reports'],
            },
        ],
      }),
    );
    final read = await storage.read();
    expect(ids(read), ['a', 'b']);
    expect(read.current!.login, 'b@example.com');
    expect(read.all.map((each) => each.site).toSet(), {GitSite.bitbucket});
  });

  test('stores several, and nothing when there are none', () async {
    expect((await storage.read()).all, isEmpty);
    await storage.write(Accounts([_account('a'), _account('b')], 'b'));
    final read = await storage.read();
    expect(ids(read), ['a', 'b']);
    expect(read.currentId, 'b');
    await storage.write(const Accounts());
    expect(await const FlutterSecureStorage().readAll(), isEmpty);
  });

  test('has each person once', () {
    final accounts = const Accounts()
        .put(_account('a', token: 'old'))
        .put(_account('b'))
        .put(_account('a', token: 'new'))
        .use('a');
    expect(ids(accounts), ['a', 'b']);
    expect(accounts.current!.token, 'new');
    expect(accounts.others.single.personId, 'b');
    expect(accounts.use('nobody').currentId, 'a');
  });

  test('one that is signed in takes the place of a removed one', () {
    final accounts = Accounts([
      _account('a'),
      _account('b', token: ''),
      _account('c'),
    ], 'a');
    expect(accounts.without('a').currentId, 'c');
    expect(accounts.without('b').currentId, 'a');
    expect(accounts.without('a').without('c').currentId, 'b');
    expect(accounts.without('a').without('b').without('c').current, isNull);
  });
}
