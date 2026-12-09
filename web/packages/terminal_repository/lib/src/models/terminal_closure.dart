import 'package:meta/meta.dart';

/// Why a terminal session ended.
enum TerminalCloseReason {
  /// The session was closed with `TerminalSession.close`.
  closedByClient,

  /// The server closed the socket normally, e.g. because the shell exited.
  sessionEnded,

  /// The connection dropped or the server closed the socket with an error.
  connectionLost,
}

/// {@template terminal_closure}
/// How a terminal session ended.
/// {@endtemplate}
@immutable
class TerminalClosure {
  /// {@macro terminal_closure}
  const new({required this.reason, this.code, this.message});

  /// Why the session ended.
  final TerminalCloseReason reason;

  /// The WebSocket close code, when the socket was closed with one.
  final int? code;

  /// The WebSocket close reason sent by the server, when there is one.
  final String? message;

  @override
  bool operator ==(Object other) =>
      other is TerminalClosure &&
      other.reason == reason &&
      other.code == code &&
      other.message == message;

  @override
  int get hashCode => Object.hash(reason, code, message);

  @override
  String toString() =>
      'TerminalClosure(reason: $reason, code: $code, message: $message)';
}
