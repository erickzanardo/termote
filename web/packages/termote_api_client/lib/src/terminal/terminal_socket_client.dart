import 'package:termote_api_client/termote_api_client.dart';

/// Opens a [WebSocketChannel] to [uri].
typedef WebSocketChannelFactory = WebSocketChannel Function(Uri uri);

/// {@template terminal_socket_client}
/// WebSocket client for the terminal endpoint of the Termote API,
/// `GET /api/containers/{id}/terminal`.
///
/// Browsers need an absolute URL for a WebSocket, so by default the URL is
/// built from the origin of the page (`Uri.base`): `https` pages connect with
/// `wss`, anything else with `ws`. Pass `baseUrl` to target another origin,
/// e.g. `http://localhost:8080` in dev mode, as with `TermoteApiClient`.
///
/// The socket is authenticated by the session cookie, which the browser sends
/// with the upgrade request.
///
/// Protocol (see docs/ARCHITECTURE.md, "Terminal bridge"):
/// - binary frames carry raw terminal I/O, in both directions;
/// - text frames carry JSON control messages, e.g.
///   `{"type":"resize","cols":120,"rows":40}`.
/// {@endtemplate}
class TerminalSocketClient {
  /// {@macro terminal_socket_client}
  ///
  /// When an `apiClient` is given, a failed connection checks the session
  /// through it, so an expired session is told apart from other failures and
  /// reported on [TermoteApiClient.sessionExpired].
  new({Uri? baseUrl, WebSocketChannelFactory? channelFactory, this._apiClient})
    : _baseUrl = _normalize(baseUrl ?? _pageOrigin()),
      _channelFactory = channelFactory ?? WebSocketChannel.connect;

  final Uri _baseUrl;
  final WebSocketChannelFactory _channelFactory;
  final TermoteApiClient? _apiClient;

  static Uri _pageOrigin() {
    final page = Uri.base;
    return Uri(
      scheme: page.scheme,
      host: page.host,
      port: page.hasPort ? page.port : null,
      path: '/',
    );
  }

  static Uri _normalize(Uri uri) =>
      uri.path.endsWith('/') ? uri : uri.replace(path: '${uri.path}/');

  /// The WebSocket URL of the terminal of the container [containerId], with
  /// the optional initial size as `cols` and `rows` query parameters.
  Uri terminalUri(String containerId, {int? cols, int? rows}) {
    final uri = _baseUrl.resolve(
      'api/containers/${Uri.encodeComponent(containerId)}/terminal',
    );
    final query = {
      if (cols != null) 'cols': '$cols',
      if (rows != null) 'rows': '$rows',
    };
    return uri.replace(
      scheme: uri.scheme == 'https' || uri.scheme == 'wss' ? 'wss' : 'ws',
      queryParameters: query.isEmpty ? null : query,
    );
  }

  /// Connects to the terminal of the container [containerId] and returns the
  /// channel once the connection is established.
  ///
  /// [cols] and [rows] set the initial size of the terminal.
  ///
  /// Throws an [UnauthorizedException] when the session has expired, and a
  /// [NetworkException] when the connection cannot be established for any
  /// other reason. Browsers do not expose the HTTP status of a refused
  /// upgrade: without an `apiClient` to check the session with, a missing
  /// session also fails with a [NetworkException].
  Future<WebSocketChannel> connect(
    String containerId, {
    int? cols,
    int? rows,
  }) async {
    final uri = terminalUri(containerId, cols: cols, rows: rows);
    try {
      final channel = _channelFactory(uri);
      await channel.ready;
      return channel;
    } on Exception catch (error) {
      if (!await checkSession()) throw const UnauthorizedException();
      throw NetworkException(error);
    }
  }

  /// Checks the session after the terminal connection failed or dropped.
  ///
  /// Resolves to `false` only when the server reports that the session is no
  /// longer valid, which [TermoteApiClient.sessionExpired] also reports. Any
  /// other outcome, including the server being unreachable, or having no
  /// `apiClient` to check with, resolves to `true`.
  Future<bool> checkSession() async {
    final apiClient = _apiClient;
    if (apiClient == null) return true;
    try {
      await apiClient.me();
    } on UnauthorizedException {
      return false;
    } on TermoteApiException {
      // Unknown: assume the session is still valid.
    }
    return true;
  }
}
