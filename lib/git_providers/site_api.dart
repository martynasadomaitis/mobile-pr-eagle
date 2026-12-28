import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';

import 'git_provider.dart';

typedef Json = Map<String, dynamic>;

/// An answer with a redirect is not followed by itself.
typedef SiteAnswer = ({
  int status,
  Uint8List bytes,
  Uri? location,
  Map<String, String> headers,
});

extension SiteAnswerText on SiteAnswer {
  String get body => _text(bytes);
}

/// Files can have any encoding, and the Git site does not tell which.
String _text(Uint8List bytes) => utf8.decode(bytes, allowMalformed: true);

http.Client createHttpClient() =>
    IOClient(HttpClient()..connectionTimeout = const Duration(seconds: 15));

/// An answer that is larger than the app can use.
class TooLargeException extends GitException {
  const TooLargeException() : super(GitFailure.tooLarge);
}

/// Sends requests to a Git site, and turns its errors into a [GitException].
abstract class SiteApi {
  SiteApi(
    this._client, {
    required this.name,
    required this._host,
    required this._isSignedIn,
    required this._authorization,
    this.onSignedOut,
  });

  final http.Client _client;

  /// How the user knows the site.
  final String name;
  final String _host;
  final bool _isSignedIn;

  /// Never sent to another site, and never written to a log.
  final String _authorization;

  /// Called when the site does not accept the token.
  final void Function()? onSignedOut;

  static const _longestWait = Duration(minutes: 1);
  static const _largestAnswer = 20 * 1024 * 1024;

  /// Asking many repositories at once would slow down everything else.
  static const _atOnce = 8;
  int _running = 0;
  final _waiting = <Completer<void>>[];

  /// Sent with every request to the site.
  Map<String, String> get headers => const {};

  /// The reason in the body of an error, or null when there is none to read.
  String? reasonIn(String body);

  Future<Json> object(Uri url) async =>
      jsonDecode(await text(url)) as Map<String, dynamic>;

  /// Fails with [TooLargeException] above [limit] bytes. [accept] asks for
  /// another form than JSON.
  Future<String> text(
    Uri url, {
    int limit = _largestAnswer,
    String? accept,
  }) async => _text(await bytes(url, limit: limit, accept: accept));

  Future<Uint8List> bytes(
    Uri url, {
    int limit = _largestAnswer,
    String? accept,
  }) async => (await get(url, limit: limit, accept: accept)).bytes;

  /// Follows redirects.
  Future<SiteAnswer> get(
    Uri url, {
    int limit = _largestAnswer,
    String? accept,
  }) async {
    var answer = await send('GET', url, limit: limit, accept: accept);
    for (var i = 0; answer.location != null; i++) {
      if (i == 5) throw GitException(GitFailure.refused, _problem);
      answer = await send(
        'GET',
        answer.location!,
        limit: limit,
        accept: accept,
      );
    }
    return answer;
  }

  Future<SiteAnswer> send(
    String method,
    Uri url, {
    Json? body,
    int limit = _largestAnswer,
    String? accept,
  }) async {
    // Without a token, a public repository would still answer.
    if (!_isSignedIn) throw const GitException(GitFailure.signedOut);
    if (!url.isScheme('https')) throw FormatException('Not a safe link', url);
    final toSite = url.host == _host;
    final abort = Completer<void>();
    final request = http.AbortableRequest(
      method,
      url,
      abortTrigger: abort.future,
    )..followRedirects = false;
    if (toSite) {
      request.headers
        ..addAll(headers)
        ..['Authorization'] = _authorization;
    }
    if (accept != null) request.headers['Accept'] = accept;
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
      if (status == 401 && toSite) onSignedOut?.call();
      throw failureOf(status, response.headers, _text(bytes));
    }
    return (
      status: status,
      bytes: bytes,
      location: location != null && (status ~/ 100 == 3 || status == 202)
          ? url.resolve(location)
          : null,
      headers: response.headers,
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

  String get _problem => '$name has a problem. Try again later.';

  GitException failureOf(
    int status,
    Map<String, String> headers,
    String body,
  ) => switch (status) {
    401 => const GitException(GitFailure.signedOut),
    403 => GitException(GitFailure.noPermission, reasonIn(body)),
    404 || 410 => const GitException(GitFailure.notFound),
    409 => GitException(GitFailure.conflict, reasonIn(body)),
    413 => const TooLargeException(),
    429 => const GitException(GitFailure.rateLimited),
    >= 500 => GitException(GitFailure.refused, _problem),
    _ => GitException(GitFailure.refused, reasonIn(body)),
  };

  /// Sends something that changes the site. Fails when that was not done.
  Future<SiteAnswer> change(String method, Uri url, [Json? body]) async {
    try {
      final answer = await send(method, url, body: body);
      if (answer.status < 300) return answer;
      // A redirect, so nothing was changed.
      throw GitException(
        GitFailure.refused,
        '$name did not do this. Try again later.',
      );
    } on TooLargeException {
      throw GitException(
        GitFailure.refused,
        '$name took too long. Check whether it is done before you try again.',
      );
    }
  }
}
