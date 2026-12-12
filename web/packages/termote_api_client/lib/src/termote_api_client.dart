import 'dart:async';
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
///
/// Whenever a request answers `401` because the session is missing or has
/// expired, [sessionExpired] emits, so the app can send the user back to the
/// login page from a single place.
///
/// Requests have no timeout: creating a container can take minutes while the
/// server pulls its image.
/// {@endtemplate}
class TermoteApiClient {
  /// {@macro termote_api_client}
  new({required this._httpClient, Uri? baseUrl})
    : _baseUrl = _normalize(baseUrl ?? Uri(path: '/'));

  final http.Client _httpClient;
  final Uri _baseUrl;
  final _sessionExpired = StreamController<void>.broadcast();

  /// Emits each time a request is refused with `401` for lack of a valid
  /// session. Failed logins, which also answer `401`, do not emit.
  Stream<void> get sessionExpired => _sessionExpired.stream;

  /// Closes [sessionExpired].
  Future<void> dispose() => _sessionExpired.close();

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
      reportsSessionExpiry: false,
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

  /// Lists the containers managed by Termote.
  Future<List<ContainerDto>> listContainers() async {
    final response = await _send(() => _httpClient.get(_uri('api/containers')));
    return _decode<List<ContainerDto>>(response, ContainerDto.listFromJson);
  }

  /// Returns the memory limits a container may be given.
  Future<MemoryLimitsDto> memoryLimits() async {
    final response = await _send(() => _httpClient.get(_uri('api/limits')));
    return _decode<MemoryLimitsDto>(response, MemoryLimitsDto.fromJson);
  }

  /// Creates and starts a container called [name].
  ///
  /// When [image] is omitted or blank the server uses its default image, and
  /// when [memory] (a limit in bytes) is omitted its default memory limit.
  /// A name conflict surfaces as a [ServerException] with status code `409`,
  /// an unknown image as one with the [ApiErrorCodes.imageNotFound] code.
  Future<ContainerDto> createContainer({
    required String name,
    String? image,
    int? memory,
  }) async {
    final trimmedImage = image?.trim();
    final requestImage = trimmedImage == null || trimmedImage.isEmpty
        ? null
        : trimmedImage;
    final response = await _send(
      () => _httpClient.post(
        _uri('api/containers'),
        headers: _jsonHeaders,
        body: jsonEncode({
          'name': name,
          'image': ?requestImage,
          'memory': ?memory,
        }),
      ),
    );
    return _decode<ContainerDto>(response, ContainerDto.fromJson);
  }

  /// Sets the memory limit of the container with [id] to [memory] bytes,
  /// keeping its filesystem and processes. Returns the updated container.
  ///
  /// A limit out of range surfaces as a [ServerException] with the
  /// [ApiErrorCodes.invalidMemory] code.
  Future<ContainerDto> updateContainerMemory(String id, int memory) async {
    final response = await _send(
      () => _httpClient.patch(
        _containerUri(id),
        headers: _jsonHeaders,
        body: jsonEncode({'memory': memory}),
      ),
    );
    return _decode<ContainerDto>(response, ContainerDto.fromJson);
  }

  /// Creates and starts a copy of the container with [id], with a copy of its
  /// files and the same resource limits, called [name]. Returns the copy.
  ///
  /// When [name] is omitted or blank the server names it `<source>-copy`.
  /// Copying a big container can take minutes. A name conflict surfaces as a
  /// [ServerException] with status code `409`.
  Future<ContainerDto> cloneContainer(String id, {String? name}) async {
    final trimmedName = name?.trim();
    final requestName = trimmedName == null || trimmedName.isEmpty
        ? null
        : trimmedName;
    final response = await _send(
      () => _httpClient.post(
        _containerUri(id, '/clone'),
        headers: _jsonHeaders,
        body: jsonEncode({'name': ?requestName}),
      ),
    );
    return _decode<ContainerDto>(response, ContainerDto.fromJson);
  }

  /// Pauses (stops) the container with [id], keeping its filesystem.
  Future<void> pauseContainer(String id) async {
    await _send(() => _httpClient.post(_containerUri(id, '/pause')));
  }

  /// Resumes (starts) the container with [id].
  Future<void> resumeContainer(String id) async {
    await _send(() => _httpClient.post(_containerUri(id, '/resume')));
  }

  /// Deletes the container with [id].
  Future<void> deleteContainer(String id) async {
    await _send(() => _httpClient.delete(_containerUri(id)));
  }

  /// Throws an [ArgumentError] when [id] is empty or made only of dots, which
  /// would resolve to another endpoint.
  Uri _containerUri(String id, [String action = '']) {
    if (id.isEmpty || id.split('').every((char) => char == '.')) {
      throw ArgumentError.value(id, 'id', 'Not a valid container id');
    }
    return _uri('api/containers/${Uri.encodeComponent(id)}$action');
  }

  Uri _uri(String path) => _baseUrl.resolve(path);

  Future<http.Response> _send(
    Future<http.Response> Function() request, {
    bool reportsSessionExpiry = true,
  }) async {
    final http.Response response;
    try {
      response = await request();
    } on Exception catch (error) {
      throw NetworkException(error);
    }

    final statusCode = response.statusCode;
    if (statusCode >= 200 && statusCode < 300) return response;
    if (statusCode == 401) {
      if (reportsSessionExpiry && !_sessionExpired.isClosed) {
        _sessionExpired.add(null);
      }
      throw const UnauthorizedException();
    }
    if (statusCode == 429) throw const TooManyRequestsException();
    final (code, message) = _error(response);
    throw ServerException(statusCode: statusCode, code: code, message: message);
  }

  /// Reads `{"error": {"code": ..., "message": ...}}` from [response].
  static (String?, String?) _error(http.Response response) {
    try {
      final body = jsonDecode(response.body);
      if (body is Map<String, dynamic>) {
        final error = body['error'];
        if (error is Map<String, dynamic>) {
          final code = error['code'];
          final message = error['message'];
          return (
            code is String ? code : null,
            message is String ? message : null,
          );
        }
      }
    } on FormatException {
      // Not JSON: no details to extract.
    }
    return (null, null);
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
