part of 'app_bloc.dart';

sealed class AppEvent extends Equatable {
  const new();

  @override
  List<Object?> get props => [];
}

/// Starts tracking the authentication status and restores the session.
final class AppStarted extends AppEvent {
  const new();
}

/// Signs the user out.
final class AppLogoutRequested extends AppEvent {
  const new();
}
