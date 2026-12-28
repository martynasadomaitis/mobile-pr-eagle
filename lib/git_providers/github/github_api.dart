import 'dart:convert';

import '../git_provider.dart';
import '../site_api.dart';

/// Sends requests to GitHub. Most data comes from its GraphQL API, which gives
/// only the fields that were asked for. Files and diffs are only in the older
/// REST API.
class GitHubApi extends SiteApi {
  GitHubApi(super._client, {required String token, super.onSignedOut})
    : super(
        name: 'GitHub',
        host: _host,
        isSignedIn: token.isNotEmpty,
        authorization: 'Bearer $token',
      );

  static const _host = 'api.github.com';
  static final _graphQl = url(['graphql']);

  /// Forms of an answer other than JSON.
  static const asFile = 'application/vnd.github.raw+json';
  static const asDiff = 'application/vnd.github.diff';

  @override
  Map<String, String> get headers => const {
    'Accept': 'application/vnd.github+json',
    'X-GitHub-Api-Version': '2022-11-28',
  };

  static Uri url(List<String> path, [Json? query]) => Uri(
    scheme: 'https',
    host: _host,
    pathSegments: path,
    queryParameters: query,
  );

  static final _link = RegExp('<([^>]+)>; rel="([a-z]+)"');

  /// The values of all pages.
  Future<List<Json>> list(Uri url) async {
    final answer = await get(url);
    final links = {
      for (final match in _link.allMatches(answer.headers['link'] ?? ''))
        match[2]: Uri.parse(match[1]!),
    };
    List<Json> values(String body) => (jsonDecode(body) as List).cast<Json>();
    final last = links['last'];
    return [
      ...values(answer.body),
      if (last != null)
        // All at once, because somebody can see thousands of repositories.
        for (final page in await Future.wait([
          for (var i = 2; i <= int.parse(last.queryParameters['page']!); i++)
            text(
              last.replace(
                queryParameters: {...last.queryParameters, 'page': '$i'},
              ),
            ),
        ]))
          ...values(page)
      else if (links['next'] case final next?)
        ...await list(next),
    ];
  }

  static const _gaps = {'FORBIDDEN', 'INSUFFICIENT_SCOPES', 'NOT_FOUND'};

  /// Answers a GraphQL [document]. GitHub leaves out parts that the token may
  /// not see. This then fails, unless it [allowsGaps].
  Future<Json> query(
    String document,
    Json variables, {
    bool allowsGaps = false,
  }) async {
    final answer = await send(
      'POST',
      _graphQl,
      body: {'query': document, 'variables': variables},
    );
    final json = jsonDecode(answer.body) as Json;
    final data = json['data'] as Json?;
    final errors = (json['errors'] as List? ?? []).cast<Json>();
    final isEmpty = data == null || data.values.every((each) => each == null);
    final serious = isEmpty || !allowsGaps
        ? errors
        : errors.where((each) => !_gaps.contains(each['type']));
    if (serious.isNotEmpty) throw _failureOf(serious.first);
    return data ?? const {};
  }

  static GitException _failureOf(Json error) {
    final message = error['message'] as String?;
    return switch (error['type']) {
      'NOT_FOUND' => const GitException(GitFailure.notFound),
      'FORBIDDEN' ||
      'INSUFFICIENT_SCOPES' => GitException(GitFailure.noPermission, message),
      'RATE_LIMIT' ||
      'RATE_LIMITED' => const GitException(GitFailure.rateLimited),
      _ => GitException(GitFailure.refused, message),
    };
  }

  @override
  GitException failureOf(
    int status,
    Map<String, String> headers,
    String body,
  ) => switch (status) {
    403
        when headers['x-ratelimit-remaining'] == '0' ||
            headers.containsKey('retry-after') ||
            body.contains('rate limit') =>
      const GitException(GitFailure.rateLimited),
    // The diff of the whole pull request has too many files or lines.
    406 => const TooLargeException(),
    _ => super.failureOf(status, headers, body),
  };

  @override
  String? reasonIn(String body) {
    try {
      final json = jsonDecode(body) as Json;
      final message = json['message'] as String;
      final errors = json['errors'] ?? const <Object>[];
      // These say what "Validation Failed" does not.
      final details = [
        for (final each in errors is List ? errors : [errors])
          if (each is String)
            each
          else if (each case {'message': final String detail})
            detail,
      ].map((each) => each.trim()).where((each) => each.isNotEmpty);
      return details.isEmpty ? message : details.join(' ');
    } on Object {
      return null;
    }
  }
}
