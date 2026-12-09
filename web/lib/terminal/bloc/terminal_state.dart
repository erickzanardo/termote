part of 'terminal_bloc.dart';

enum TerminalStatus {
  /// A shell is being opened.
  connecting,

  /// A shell is open.
  connected,

  /// The shell ended, see [TerminalState.closeReason].
  disconnected,

  /// The shell could not be opened.
  error,
}

final class TerminalState extends Equatable {
  const new({
    this.status = TerminalStatus.connecting,
    this.closeReason,
    this.output,
  });

  final TerminalStatus status;

  /// Why the shell ended. Set when [status] is [TerminalStatus.disconnected].
  final TerminalCloseReason? closeReason;

  /// The text written by the current shell, escape sequences included.
  ///
  /// Set once the shell is open, and kept after it ends so its last output
  /// still arrives. Each shell has its own stream; output arriving before
  /// it is listened to is buffered. It can be listened to once.
  final Stream<String>? output;

  @override
  List<Object?> get props => [status, closeReason, output];
}
