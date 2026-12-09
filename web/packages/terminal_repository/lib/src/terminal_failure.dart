/// {@template terminal_connection_failure}
/// Thrown when a terminal session cannot be opened.
///
/// Browsers do not expose why a WebSocket upgrade was refused, so this covers
/// a missing session, an unknown or stopped container and an unreachable
/// server alike.
/// {@endtemplate}
class TerminalConnectionFailure implements Exception {
  /// {@macro terminal_connection_failure}
  const new(this.error);

  /// The underlying error.
  final Object error;

  @override
  String toString() => 'TerminalConnectionFailure($error)';
}
