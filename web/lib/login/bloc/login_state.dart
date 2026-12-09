part of 'login_bloc.dart';

enum LoginStatus { initial, inProgress, success, failure }

/// Why the last login attempt failed.
enum LoginError { invalidCredentials, tooManyAttempts, network, server }

final class LoginState extends Equatable {
  const new({
    this.username = '',
    this.password = '',
    this.status = LoginStatus.initial,
    this.error,
  });

  final String username;
  final String password;
  final LoginStatus status;

  /// Set when [status] is [LoginStatus.failure].
  final LoginError? error;

  /// Whether both fields are filled in.
  bool get isValid => username.isNotEmpty && password.isNotEmpty;

  /// Whether the form can be submitted now.
  bool get canSubmit =>
      isValid &&
      status != LoginStatus.inProgress &&
      status != LoginStatus.success;

  LoginState copyWith({
    String? username,
    String? password,
    LoginStatus? status,
    LoginError? Function()? error,
  }) {
    return LoginState(
      username: username ?? this.username,
      password: password ?? this.password,
      status: status ?? this.status,
      error: error != null ? error() : this.error,
    );
  }

  @override
  List<Object?> get props => [username, password, status, error];
}
