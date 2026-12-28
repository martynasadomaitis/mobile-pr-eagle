import 'package:http/http.dart' as http;

import '../account.dart';
import '../git_provider.dart';
import '../site_api.dart';
import '../site_connection.dart';
import 'bitbucket_api.dart';
import 'bitbucket_git_provider.dart';

class BitbucketConnection implements SiteConnection {
  BitbucketConnection(
    http.Client client, {
    required this.email,
    required this.token,
    void Function()? onSignedOut,
  }) : _api = BitbucketApi(
         client,
         email: email,
         token: token,
         onSignedOut: onSignedOut,
       );

  final String email;
  final String token;
  final BitbucketApi _api;

  @override
  Future<Account> account() async {
    final user = await _api.object(
      BitbucketApi.url(['user'], {'fields': 'uuid,display_name'}),
    );
    return Account(
      login: email,
      token: token,
      personId: user['uuid'] as String,
      name: user['display_name'] as String,
    );
  }

  @override
  Future<List<String>> workspaces() async => [
    for (final each in await _api.list(
      BitbucketApi.url(
        ['user', 'workspaces'],
        {'pagelen': '100', 'fields': 'next,values.workspace.slug'},
      ),
    ))
      (each['workspace'] as Json)['slug'] as String,
  ]..sort();

  @override
  Future<List<String>> repositories(String workspace) async => [
    for (final each in await _api.list(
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

  @override
  GitProvider provider({
    required String me,
    required List<String> repositories,
  }) => BitbucketGitProvider(_api, me: me, repositories: repositories);
}
