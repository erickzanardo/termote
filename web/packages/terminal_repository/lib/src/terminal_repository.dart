import 'dart:async';

import 'package:terminal_repository/terminal_repository.dart';
import 'package:termote_api_client/termote_api_client.dart';

/// {@template terminal_repository}
/// Opens interactive terminal sessions to Termote containers.
/// {@endtemplate}
class TerminalRepository {
  /// {@macro terminal_repository}
  const new({required this._client});

  final TerminalSocketClient _client;

  /// Opens a shell in the container [containerId].
  ///
  /// [cols] and [rows] set the initial size of the terminal.
  ///
  /// Each call starts a new shell. Throws a [TerminalConnectionFailure] when
  /// the connection cannot be established.
  ///
  /// When the connection fails, or later drops, the session is checked, so
  /// an expired session is reported through the API client and the user can
  /// be sent back to the login page.
  Future<TerminalSession> openSession(
    String containerId, {
    int? cols,
    int? rows,
  }) async {
    final WebSocketChannel channel;
    try {
      channel = await _client.connect(containerId, cols: cols, rows: rows);
    } on TermoteApiException catch (error) {
      throw TerminalConnectionFailure(error);
    }
    final session = TerminalSession(channel);
    unawaited(
      session.closed.then((closure) async {
        if (closure.reason == TerminalCloseReason.connectionLost) {
          await _client.checkSession();
        }
      }),
    );
    return session;
  }
}
