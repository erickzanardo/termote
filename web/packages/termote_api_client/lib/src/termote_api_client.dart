import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:termote_api_client/termote_api_client.dart';

/// {@template termote_api_client}
/// HTTP client for the Termote API.
///
/// By default requests use relative URLs (`/api/...`), so the web portal
/// talks to the server it was served from. Pass `baseUrl` to target another
/// origin, e.g. `http://localhost:8080` when running `flutter run -d chrome`
/// against a local server.
///
/// Authentication relies on the session cookie set by the server, which the
/// browser manages. When the API lives on a different origin (dev mode),
/// inject a `BrowserClient` from `package:http/browser_client.dart` with
/// `withCredentials` set to `true` so the cookie is sent and stored.
/// {@endtemplate}
class TermoteApiClient {
  /// {@macro termote_api_client}
  new({required this._httpClient, Uri? baseUrl})
    : _baseUrl = _normalize(baseUrl ?? Uri(path: '/'));

  final http.Client _httpClient;
  final Uri _baseUrl;

  static Uri _normalize(Uri uri) =>
      uri.path.endsWith('/') ? uri : uri.replace(path: '${uri.path}/');

  static const _jsonHeaders = {'Content-Type': 'application/json'};

  /// Signs in with [username] and [password].
  ///
  /// On success the server sets the session cookie.
  /// Throws [UnauthorizedException] when the credentials are wrong and
  /// [TooManyRequestsException] when login is rate limited.
  Future<void> login({
    required String username,
    required String password,
  }) async {
    await _send(
      () => _httpClient.post(
        _uri('api/auth/login'),
        headers: _jsonHeaders,
        body: jsonEncode({'username': username, 'password': password}),
      ),
    );
  }

  /// Ends the current session.
  Future<void> logout() async {
    await _send(() => _httpClient.post(_uri('api/auth/logout')));
  }

  /// Returns the signed in user.
  ///
  /// Throws [UnauthorizedException] when there is no valid session.
  Future<AuthUser> me() async {
    final response = await _send(() => _httpClient.get(_uri('api/auth/me')));
    return _decode<AuthUser>(response, AuthUser.fromJson);
  }

  Uri _uri(String path) => _baseUrl.resolve(path);

  Future<http.Response> _send(Future<http.Response> Function() request) async {
    final http.Response response;
    try {
      response = await request();
    } on Exception catch (error) {
      throw NetworkException(error);
    }

    final statusCode = response.statusCode;
    if (statusCode >= 200 && statusCode < 300) return response;
    if (statusCode == 401) throw const UnauthorizedException();
    if (statusCode == 429) throw const TooManyRequestsException();
    throw ServerException(
      statusCode: statusCode,
      message: _errorMessage(response),
    );
  }

  static String? _errorMessage(http.Response response) {
    try {
      final body = jsonDecode(response.body);
      if (body is Map<String, dynamic> && body['error'] is String) {
        return body['error'] as String;
      }
    } on FormatException {
      // Not JSON: no message to extract.
    }
    return null;
  }

  static T _decode<T>(
    http.Response response,
    T Function(Map<String, dynamic>) fromJson,
  ) {
    try {
      final body = jsonDecode(response.body);
      if (body is! Map<String, dynamic>) {
        throw const FormatException('Expected a JSON object');
      }
      return fromJson(body);
    } on FormatException catch (error) {
      throw MalformedResponseException(error);
    }
  }
}
