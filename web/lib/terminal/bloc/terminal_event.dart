part of 'terminal_bloc.dart';

sealed class TerminalEvent extends Equatable {
  const new();

  @override
  List<Object?> get props => [];
}

/// Opens a shell in the container, closing the current one if any.
final class TerminalConnectRequested extends TerminalEvent {
  const new();
}

/// Sends [data], typed or pasted by the user, to the shell.
final class TerminalInputSent extends TerminalEvent {
  const new(this.data);

  final String data;

  @override
  List<Object?> get props => [data];
}

/// The terminal now fits [cols] columns and [rows] rows.
final class TerminalResized extends TerminalEvent {
  const new({required this.cols, required this.rows});

  final int cols;
  final int rows;

  @override
  List<Object?> get props => [cols, rows];
}

/// The [session] ended as described by [closure].
///
/// Internal, never compared, so it keeps the empty props.
final class _TerminalSessionClosed extends TerminalEvent {
  const new(this.session, this.closure);

  final TerminalSession session;
  final TerminalClosure closure;
}
