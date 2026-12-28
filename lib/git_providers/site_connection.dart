import 'package:http/http.dart' as http;

import 'account.dart';
import 'bitbucket/bitbucket_connection.dart';
import 'git_provider.dart';
import 'github/github_connection.dart';

/// What the app needs from a Git site around the pull requests: whose token it
/// has, and which repositories there are to follow. Every request throws a
/// [GitException] when it fails.
abstract interface class SiteConnection {
  factory SiteConnection(
    GitSite site,
    http.Client client, {
    required String login,
    required String token,
    void Function()? onSignedOut,
  }) => switch (site) {
    GitSite.bitbucket => BitbucketConnection(
      client,
      email: login,
      token: token,
      onSignedOut: onSignedOut,
    ),
    GitSite.github => GitHubConnection(
      client,
      token: token,
      onSignedOut: onSignedOut,
    ),
  };

  /// Whose token this is, without anything to follow.
  Future<Account> account();

  /// The short names of the workspaces that the user can see.
  Future<List<String>> workspaces();

  /// The repositories of a workspace that the user can see, such as
  /// `acme-pay/billing-api`, with the last changed one first.
  Future<List<String>> repositories(String workspace);

  /// [me] is the [Account.personId] of the user.
  GitProvider provider({
    required String me,
    required List<String> repositories,
  });
}
