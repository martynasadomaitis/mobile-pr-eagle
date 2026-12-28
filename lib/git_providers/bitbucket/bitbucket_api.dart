import 'dart:convert';

import '../git_provider.dart';
import '../site_api.dart';

/// Sends requests to Bitbucket Cloud.
class BitbucketApi extends SiteApi {
  BitbucketApi(
    super._client, {
    required String email,
    required String token,
    super.onSignedOut,
  }) : super(
         name: 'Bitbucket',
         host: _host,
         isSignedIn: token.isNotEmpty,
         authorization: 'Basic ${base64Encode(utf8.encode('$email:$token'))}',
       );

  static const _host = 'api.bitbucket.org';

  /// The address of [path] below `/2.0`. A list in [query] repeats its name.
  static Uri url(List<String> path, [Json? query]) => Uri(
    scheme: 'https',
    host: _host,
    pathSegments: ['2.0', ...path],
    queryParameters: query,
  );

  /// The values of all pages.
  Future<List<Json>> list(Uri url) async {
    final values = <Json>[];
    for (Uri? next = url; next != null;) {
      final page = await object(next);
      values.addAll((page['values'] as List).cast<Json>());
      final link = page['next'] as String?;
      next = link == null ? null : Uri.parse(link);
    }
    return values;
  }

  @override
  GitException failureOf(
    int status,
    Map<String, String> headers,
    String body,
  ) => status == 555
      // Bitbucket's own number for something that takes it too long.
      ? const TooLargeException()
      : super.failureOf(status, headers, body);

  @override
  String? reasonIn(String body) {
    try {
      final {'error': Map<String, dynamic> error} = jsonDecode(body) as Json;
      final message = (error['message'] as String).trim();
      return switch (error['detail']) {
        {'required': final List<dynamic> needed} when needed.isNotEmpty =>
          '$message Needed: ${needed.join(', ')}.',
        final String detail when detail.trim().isNotEmpty =>
          '$message ${detail.trim()}',
        _ => message.isEmpty ? null : message,
      };
    } on Object {
      return null;
    }
  }
}
