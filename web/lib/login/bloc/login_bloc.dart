import 'package:authentication_repository/authentication_repository.dart';
import 'package:bloc/bloc.dart';
import 'package:equatable/equatable.dart';

part 'login_event.dart';
part 'login_state.dart';

class LoginBloc extends Bloc<LoginEvent, LoginState> {
  new({required this._authenticationRepository}) : super(const LoginState()) {
    on<LoginUsernameChanged>(_onUsernameChanged);
    on<LoginPasswordChanged>(_onPasswordChanged);
    on<LoginSubmitted>(_onSubmitted);
  }

  final AuthenticationRepository _authenticationRepository;

  void _onUsernameChanged(
    LoginUsernameChanged event,
    Emitter<LoginState> emit,
  ) {
    emit(_edited(state.copyWith(username: event.username)));
  }

  void _onPasswordChanged(
    LoginPasswordChanged event,
    Emitter<LoginState> emit,
  ) {
    emit(_edited(state.copyWith(password: event.password)));
  }

  /// Editing a field clears the error of the previous attempt.
  LoginState _edited(LoginState state) => state.status == LoginStatus.failure
      ? state.copyWith(status: LoginStatus.initial, error: () => null)
      : state;

  Future<void> _onSubmitted(
    LoginSubmitted event,
    Emitter<LoginState> emit,
  ) async {
    if (!state.canSubmit) return;
    emit(state.copyWith(status: LoginStatus.inProgress, error: () => null));
    try {
      await _authenticationRepository.logIn(
        username: state.username,
        password: state.password,
      );
      emit(state.copyWith(status: LoginStatus.success));
    } on AuthenticationFailure catch (failure) {
      emit(
        state.copyWith(
          status: LoginStatus.failure,
          error: () => switch (failure) {
            InvalidCredentialsFailure() => LoginError.invalidCredentials,
            TooManyAttemptsFailure() => LoginError.tooManyAttempts,
            NetworkFailure() => LoginError.network,
            ServerFailure() => LoginError.server,
          },
        ),
      );
    }
  }
}
