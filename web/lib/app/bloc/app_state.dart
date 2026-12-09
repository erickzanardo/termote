part of 'app_bloc.dart';

final class AppState extends Equatable {
  const new({this.status = AuthStatus.unknown});

  final AuthStatus status;

  @override
  List<Object?> get props => [status];
}
