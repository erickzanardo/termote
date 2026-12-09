import 'dart:async';
import 'dart:convert';

import 'package:bloc/bloc.dart';
import 'package:equatable/equatable.dart';
import 'package:terminal_repository/terminal_repository.dart';

part 'terminal_event.dart';
part 'terminal_state.dart';

/// Runs a shell in the container [_containerId] and carries its I/O.
///
/// What the shell writes comes out of [TerminalState.output]; what the user
/// types goes in with [TerminalInputSent].
class TerminalBloc extends Bloc<TerminalEvent, TerminalState> {
  new({required this._terminalRepository, required this._containerId})
    : super(const TerminalState()) {
    on<TerminalConnectRequested>(_onConnectRequested);
    on<TerminalInputSent>((event, _) => _session?.write(event.data));
    on<TerminalResized>(_onResized);
    on<_TerminalSessionClosed>(_onSessionClosed);
  }

  final TerminalRepository _terminalRepository;
  final String _containerId;

  TerminalSession? _session;
  ({int cols, int rows})? _size;
  var _connecting = false;

  Future<void> _onConnectRequested(
    TerminalConnectRequested event,
    Emitter<TerminalState> emit,
  ) async {
    if (_connecting) return;
    _connecting = true;
    try {
      _closeSession();
      emit(const TerminalState());
      final size = _size;
      final TerminalSession session;
      try {
        session = await _terminalRepository.openSession(
          _containerId,
          cols: size?.cols,
          rows: size?.rows,
        );
      } on TerminalConnectionFailure catch (failure, stackTrace) {
        emit(const TerminalState(status: TerminalStatus.error));
        addError(failure, stackTrace);
        return;
      }
      if (isClosed) {
        unawaited(session.close());
        return;
      }
      _session = session;
      // The terminal may have been resized while the shell was opening.
      final current = _size;
      if (current != null && current != size) {
        session.resize(current.cols, current.rows);
      }
      unawaited(
        session.closed.then((closure) {
          if (!isClosed) add(_TerminalSessionClosed(session, closure));
        }),
      );
      emit(
        TerminalState(
          status: TerminalStatus.connected,
          // A chunked decoder: a character can be split across two frames.
          output: const Utf8Decoder(allowMalformed: true).bind(session.output),
        ),
      );
    } finally {
      _connecting = false;
    }
  }

  void _onResized(TerminalResized event, Emitter<TerminalState> emit) {
    _size = (cols: event.cols, rows: event.rows);
    _session?.resize(event.cols, event.rows);
  }

  void _onSessionClosed(
    _TerminalSessionClosed event,
    Emitter<TerminalState> emit,
  ) {
    // A session replaced by a reconnect ends after the new one opened.
    if (!identical(event.session, _session)) return;
    _session = null;
    emit(
      TerminalState(
        status: TerminalStatus.disconnected,
        closeReason: event.closure.reason,
        // Kept, so the shell's last words still reach the screen.
        output: state.output,
      ),
    );
  }

  void _closeSession() {
    unawaited(_session?.close());
    _session = null;
  }

  @override
  Future<void> close() {
    _closeSession();
    return super.close();
  }
}
