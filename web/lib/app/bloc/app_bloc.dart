import 'dart:async';

import 'package:authentication_repository/authentication_repository.dart';
import 'package:bloc/bloc.dart';
import 'package:equatable/equatable.dart';

part 'app_event.dart';
part 'app_state.dart';

/// Tracks the authentication status, which drives the router redirects.
class AppBloc extends Bloc<AppEvent, AppState> {
  new({required this._authenticationRepository}) : super(const AppState()) {
    on<AppStarted>(_onStarted);
    on<AppLogoutRequested>(_onLogoutRequested);
  }

  final AuthenticationRepository _authenticationRepository;

  Future<void> _onStarted(AppStarted event, Emitter<AppState> emit) {
    unawaited(_restoreSession());
    return emit.forEach(
      _authenticationRepository.status,
      onData: (status) => AppState(status: status),
    );
  }

  Future<void> _restoreSession() async {
    try {
      await _authenticationRepository.restoreSession();
    } on AuthenticationFailure catch (error, stackTrace) {
      // The status is already unauthenticated: only report the failure.
      if (!isClosed) addError(error, stackTrace);
    }
  }

  Future<void> _onLogoutRequested(
    AppLogoutRequested event,
    Emitter<AppState> emit,
  ) async {
    // Reset first, so a repeated failure is reported again.
    if (state.logoutFailed) emit(AppState(status: state.status));
    try {
      await _authenticationRepository.logOut();
    } on AuthenticationFailure catch (error, stackTrace) {
      // The status is unchanged: the user is still signed in.
      emit(AppState(status: state.status, logoutFailed: true));
      addError(error, stackTrace);
    }
  }
}
