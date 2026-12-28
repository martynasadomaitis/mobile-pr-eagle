import 'package:http/http.dart' as http;

import '../account.dart';
import '../git_provider.dart';
import '../site_connection.dart';
import 'github_api.dart';
import 'github_git_provider.dart';
import 'github_mapping.dart';

class GitHubConnection implements SiteConnection {
  GitHubConnection(
    http.Client client, {
    required this.token,
    void Function()? onSignedOut,
  }) : _api = GitHubApi(client, token: token, onSignedOut: onSignedOut);

  final String token;
  final GitHubApi _api;

  /// Everything that the user can see. GitHub has no list for each owner that
  /// also has private repositories.
  Future<List<String>>? _loading;

  @override
  Future<Account> account() async {
    final user = await _api.object(GitHubApi.url(['user']));
    final login = user['login'] as String;
    return Account(
      site: GitSite.github,
      login: login,
      token: token,
      personId: GitHubMapping.personId(user['id'] as int),
      name: switch (user['name']) {
        final String name when name.trim().isNotEmpty => name.trim(),
        _ => login,
      },
    );
  }

  @override
  Future<List<String>> workspaces() async => {
    for (final each in await (_loading = _load())) each.split('/').first,
  }.toList()..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));

  @override
  Future<List<String>> repositories(String workspace) async {
    final loading = _loading ??= _load();
    try {
      return [
        for (final each in await loading)
          if (each.split('/').first == workspace) each,
      ];
    } on GitException {
      // The next try needs another answer.
      if (identical(loading, _loading)) _loading = null;
      rethrow;
    }
  }

  Future<List<String>> _load() async => [
    for (final each in await _api.list(
      GitHubApi.url(['user', 'repos'], {'per_page': '100', 'sort': 'pushed'}),
    ))
      each['full_name'] as String,
  ];

  @override
  GitProvider provider({
    required String me,
    required List<String> repositories,
  }) => GitHubGitProvider(_api, me: me, repositories: repositories);
}
