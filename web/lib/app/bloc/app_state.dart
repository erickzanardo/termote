part of 'app_bloc.dart';

final class AppState extends Equatable {
  const new({this.status = AuthStatus.unknown, this.logoutFailed = false});

  final AuthStatus status;

  /// Whether the last logout attempt failed, leaving the user signed in.
  final bool logoutFailed;

  @override
  List<Object?> get props => [status, logoutFailed];
}
