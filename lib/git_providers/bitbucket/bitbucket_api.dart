import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';

import '../git_provider.dart';

typedef Json = Map<String, dynamic>;

/// An answer with a redirect is not followed by itself.
typedef BitbucketAnswer = ({int status, Uint8List bytes, Uri? location});

extension BitbucketAnswerText on BitbucketAnswer {
  String get body => _text(bytes);
}

/// Files can have any encoding, and Bitbucket does not tell which.
String _text(Uint8List bytes) => utf8.decode(bytes, allowMalformed: true);

http.Client createHttpClient() =>
    IOClient(HttpClient()..connectionTimeout = const Duration(seconds: 15));

/// An answer that is larger than the app can use.
class TooLargeException extends GitException {
  const TooLargeException() : super(GitFailure.tooLarge);
}

/// Sends requests to Bitbucket Cloud, and turns its errors into a
/// [GitException].
class BitbucketApi {
  BitbucketApi(
    this._client, {
    required String email,
    required String token,
    this.onSignedOut,
  }) : _isSignedIn = token.isNotEmpty,
       _authorization = 'Basic ${base64Encode(utf8.encode('$email:$token'))}';

  final http.Client _client;
  final bool _isSignedIn;

  /// Never sent to another site, and never written to a log.
  final String _authorization;

  /// Called when Bitbucket does not accept the token.
  final void Function()? onSignedOut;

  static const _host = 'api.bitbucket.org';
  static const _longestWait = Duration(minutes: 1);
  static const _largestAnswer = 20 * 1024 * 1024;

  /// Asking many repositories at once would slow down everything else.
  static const _atOnce = 8;
  int _running = 0;
  final _waiting = <Completer<void>>[];

  /// The address of [path] below `/2.0`. A list in [query] repeats its name.
  static Uri url(List<String> path, [Json? query]) => Uri(
    scheme: 'https',
    host: _host,
    pathSegments: ['2.0', ...path],
    queryParameters: query,
  );

  Future<Json> object(Uri url) async =>
      jsonDecode(await text(url)) as Map<String, dynamic>;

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

  /// Fails with [TooLargeException] above [limit] bytes.
  Future<String> text(Uri url, {int limit = _largestAnswer}) async =>
      _text(await bytes(url, limit: limit));

  Future<Uint8List> bytes(Uri url, {int limit = _largestAnswer}) async {
    var answer = await send('GET', url, limit: limit);
    for (var i = 0; answer.location != null; i++) {
      if (i == 5) throw const GitException(GitFailure.refused, _problem);
      answer = await send('GET', answer.location!, limit: limit);
    }
    return answer.bytes;
  }

  Future<BitbucketAnswer> send(
    String method,
    Uri url, {
    Json? body,
    int limit = _largestAnswer,
  }) async {
    // Without a token, a public repository would still answer.
    if (!_isSignedIn) throw const GitException(GitFailure.signedOut);
    if (!url.isScheme('https')) throw FormatException('Not a safe link', url);
    final toBitbucket = url.host == _host;
    final abort = Completer<void>();
    final request = http.AbortableRequest(
      method,
      url,
      abortTrigger: abort.future,
    )..followRedirects = false;
    if (toBitbucket) request.headers['Authorization'] = _authorization;
    if (body != null) {
      request
        ..headers['Content-Type'] = 'application/json'
        ..bodyBytes = utf8.encode(jsonEncode(body));
    }
    final http.StreamedResponse response;
    final Uint8List bytes;
    try {
      (response, bytes) = await _inTurn(
        () => _receive(request, limit).timeout(_longestWait),
      );
    } on GitException {
      rethrow;
    } on TimeoutException {
      // Otherwise it would keep its connection, and other requests would wait.
      abort.complete();
      throw const GitException(GitFailure.offline);
    } on Exception catch (error) {
      if (error is http.ClientException || error is IOException) {
        throw const GitException(GitFailure.offline);
      }
      rethrow;
    }
    final location = response.headers['location'];
    final status = response.statusCode;
    if (status >= 400) {
      // Another site, such as the one with large files, knows nothing about
      // the token.
      if (status == 401 && toBitbucket) onSignedOut?.call();
      throw _failure(status, _text(bytes));
    }
    return (
      status: status,
      bytes: bytes,
      location: location != null && (status ~/ 100 == 3 || status == 202)
          ? url.resolve(location)
          : null,
    );
  }

  /// The latest goes first, because it is for what the user looks at now.
  Future<T> _inTurn<T>(Future<T> Function() request) async {
    if (_running < _atOnce) {
      _running++;
    } else {
      final turn = Completer<void>();
      _waiting.add(turn);
      await turn.future;
    }
    try {
      return await request();
    } finally {
      _waiting.isEmpty ? _running-- : _waiting.removeLast().complete();
    }
  }

  Future<(http.StreamedResponse, Uint8List)> _receive(
    http.Request request,
    int limit,
  ) async {
    final response = await _client.send(request);
    final bytes = BytesBuilder(copy: false);
    await for (final part in response.stream) {
      bytes.add(part);
      if (bytes.length > limit) throw const TooLargeException();
    }
    return (response, bytes.takeBytes());
  }

  static const _problem = 'Bitbucket has a problem. Try again later.';

  static GitException _failure(int status, String body) => switch (status) {
    401 => const GitException(GitFailure.signedOut),
    403 => GitException(GitFailure.noPermission, _reason(body)),
    404 || 410 => const GitException(GitFailure.notFound),
    409 => GitException(GitFailure.conflict, _reason(body)),
    429 => const GitException(GitFailure.rateLimited),
    // Bitbucket's own number for something that takes it too long.
    413 || 555 => const TooLargeException(),
    >= 500 => const GitException(GitFailure.refused, _problem),
    _ => GitException(GitFailure.refused, _reason(body)),
  };

  /// The reason that Bitbucket gives, or null when there is none to read.
  static String? _reason(String body) {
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
