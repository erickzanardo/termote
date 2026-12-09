import 'dart:async';

import 'package:authentication_repository/authentication_repository.dart';
import 'package:termote_api_client/termote_api_client.dart';

/// {@template authentication_repository}
/// Manages the authentication state of the web portal.
///
/// The status starts as [AuthStatus.unknown]. Call [restoreSession] at
/// startup to find out whether the browser already holds a valid session.
///
/// Whenever any API request reports that the session has expired, e.g.
/// because it timed out or the server restarted, the status becomes
/// [AuthStatus.unauthenticated].
/// {@endtemplate}
class AuthenticationRepository {
  /// {@macro authentication_repository}
  new({required this._apiClient}) {
    _sessionExpiredSubscription = _apiClient.sessionExpired.listen(
      (_) => _update(AuthStatus.unauthenticated, null),
    );
  }

  final TermoteApiClient _apiClient;
  final _controller = StreamController<AuthStatus>.broadcast();
  late final StreamSubscription<void> _sessionExpiredSubscription;

  AuthStatus _status = AuthStatus.unknown;
  User? _currentUser;

  /// The current authentication status.
  AuthStatus get currentStatus => _status;

  /// The signed in user, or `null` when nobody is signed in.
  User? get currentUser => _currentUser;

  /// Emits the current status on listen, then every status change.
  ///
  /// The listener subscribes to changes synchronously, so no change made
  /// right after listening is missed.
  Stream<AuthStatus> get status => Stream.multi((listener) {
    listener.add(_status);
    final subscription = _controller.stream.listen(
      listener.add,
      onDone: listener.close,
    );
    listener.onCancel = subscription.cancel;
  });

  /// Checks whether the browser already holds a valid session.
  ///
  /// Resolves the status to [AuthStatus.authenticated] or
  /// [AuthStatus.unauthenticated]. When the session cannot be checked, the
  /// status becomes [AuthStatus.unauthenticated] and an
  /// [AuthenticationFailure] is thrown.
  Future<void> restoreSession() async {
    try {
      final user = await _apiClient.me();
      _update(AuthStatus.authenticated, User(username: user.username));
    } on UnauthorizedException {
      _update(AuthStatus.unauthenticated, null);
    } on TermoteApiException catch (error) {
      _update(AuthStatus.unauthenticated, null);
      throw _mapException(error);
    }
  }

  /// Signs in with [username] and [password].
  ///
  /// Throws an [AuthenticationFailure] when signing in fails, leaving the
  /// status unchanged.
  Future<void> logIn({
    required String username,
    required String password,
  }) async {
    try {
      await _apiClient.login(username: username, password: password);
    } on TermoteApiException catch (error) {
      throw _mapException(error);
    }
    _update(AuthStatus.authenticated, User(username: username));
  }

  /// Signs out.
  ///
  /// A session the server no longer knows about counts as signed out. Throws
  /// an [AuthenticationFailure] on any other error, leaving the status
  /// unchanged.
  Future<void> logOut() async {
    try {
      await _apiClient.logout();
    } on UnauthorizedException {
      // The session already expired: nothing left to end.
    } on TermoteApiException catch (error) {
      throw _mapException(error);
    }
    _update(AuthStatus.unauthenticated, null);
  }

  /// Closes the [status] stream.
  Future<void> dispose() async {
    await _sessionExpiredSubscription.cancel();
    await _controller.close();
  }

  void _update(AuthStatus status, User? user) {
    _currentUser = user;
    if (status == _status) return;
    _status = status;
    _controller.add(status);
  }

  static AuthenticationFailure _mapException(TermoteApiException error) =>
      switch (error) {
        UnauthorizedException() => InvalidCredentialsFailure(error),
        TooManyRequestsException() => TooManyAttemptsFailure(error),
        NetworkException() => NetworkFailure(error),
        ServerException() ||
        MalformedResponseException() => ServerFailure(error),
      };
}
