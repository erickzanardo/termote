/// {@template authentication_failure}
/// Base class for every error thrown by the `AuthenticationRepository`.
/// {@endtemplate}
sealed class AuthenticationFailure implements Exception {
  /// {@macro authentication_failure}
  const new(this.error);

  /// The underlying error.
  final Object error;
}

/// {@template invalid_credentials_failure}
/// Thrown when logging in with a wrong username or password.
/// {@endtemplate}
final class InvalidCredentialsFailure extends AuthenticationFailure {
  /// {@macro invalid_credentials_failure}
  const new(super.error);

  @override
  String toString() => 'InvalidCredentialsFailure($error)';
}

/// {@template too_many_attempts_failure}
/// Thrown when login is rate limited after too many attempts.
/// {@endtemplate}
final class TooManyAttemptsFailure extends AuthenticationFailure {
  /// {@macro too_many_attempts_failure}
  const new(super.error);

  @override
  String toString() => 'TooManyAttemptsFailure($error)';
}

/// {@template network_failure}
/// Thrown when the server could not be reached.
/// {@endtemplate}
final class NetworkFailure extends AuthenticationFailure {
  /// {@macro network_failure}
  const new(super.error);

  @override
  String toString() => 'NetworkFailure($error)';
}

/// {@template server_failure}
/// Thrown when the server answered with an unexpected error or response.
/// {@endtemplate}
final class ServerFailure extends AuthenticationFailure {
  /// {@macro server_failure}
  const new(super.error);

  @override
  String toString() => 'ServerFailure($error)';
}
