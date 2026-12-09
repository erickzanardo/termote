part of 'login_bloc.dart';

sealed class LoginEvent extends Equatable {
  const new();

  @override
  List<Object?> get props => [];
}

final class LoginUsernameChanged extends LoginEvent {
  const new(this.username);

  final String username;

  @override
  List<Object?> get props => [username];
}

final class LoginPasswordChanged extends LoginEvent {
  const new(this.password);

  final String password;

  @override
  List<Object?> get props => [password];
}

final class LoginSubmitted extends LoginEvent {
  const new();
}
