import 'dart:async';

import 'package:authentication_repository/authentication_repository.dart';
import 'package:flutter/foundation.dart';
import 'package:go_router/go_router.dart';
import 'package:termote/app/bloc/app_bloc.dart';
import 'package:termote/app/view/splash_page.dart';
import 'package:termote/home/home.dart';
import 'package:termote/login/login.dart';
import 'package:termote/terminal/terminal.dart';

/// Creates the app's [GoRouter], guarded by the [appBloc] status.
///
/// [refreshListenable] must notify whenever the [appBloc] status changes, so
/// the redirects are evaluated again; see [StreamListenable].
///
/// While the status is unknown every location shows the [SplashPage].
/// Unauthenticated users are sent to the [LoginPage] and authenticated users
/// away from it. The location the user asked for is kept in the `from` query
/// parameter, so a page refresh or a login lands back on it.
///
/// Leaving the [TerminalPage] while a shell is connected asks first, through
/// the [terminalLeaveGuard].
GoRouter createAppRouter({
  required AppBloc appBloc,
  required Listenable refreshListenable,
  String initialLocation = HomePage.path,
  TerminalLeaveGuard? terminalLeaveGuard,
}) {
  final leaveGuard = terminalLeaveGuard ?? TerminalLeaveGuard();
  return GoRouter(
    initialLocation: initialLocation,
    refreshListenable: refreshListenable,
    redirect: (context, state) => redirectFor(appBloc.state.status, state.uri),
    routes: [
      GoRoute(
        path: SplashPage.path,
        builder: (context, state) => const SplashPage(),
      ),
      GoRoute(
        path: LoginPage.path,
        builder: (context, state) => const LoginPage(),
      ),
      GoRoute(
        path: HomePage.path,
        builder: (context, state) => const HomePage(),
        routes: [
          GoRoute(
            path: TerminalPage.path,
            // Also called by the browser's back button, through the new
            // location it reports, and by redirects such as a logout.
            onExit: (context, state) => leaveGuard.confirmLeave(context),
            builder: (context, state) => TerminalPage(
              containerId: state.pathParameters['id']!,
              leaveGuard: leaveGuard,
              containerName:
                  state.uri.queryParameters[TerminalPage.nameParameter],
            ),
          ),
        ],
      ),
    ],
  );
}

/// Where to send a user with the given [status] who asked for [uri], or
/// `null` to stay.
@visibleForTesting
String? redirectFor(AuthStatus status, Uri uri) {
  final onSplash = uri.path == SplashPage.path;
  final onLogin = uri.path == LoginPage.path;
  final from = onSplash || onLogin
      ? _safeLocation(uri.queryParameters['from'])
      : uri.toString();

  return switch (status) {
    AuthStatus.unknown => onSplash ? null : _withFrom(SplashPage.path, from),
    AuthStatus.unauthenticated =>
      onLogin ? null : _withFrom(LoginPage.path, from),
    AuthStatus.authenticated =>
      onSplash || onLogin ? from ?? HomePage.path : null,
  };
}

String _withFrom(String path, String? from) {
  if (from == null || from == HomePage.path) return path;
  return Uri(path: path, queryParameters: {'from': from}).toString();
}

/// Only in-app locations are accepted as redirect targets.
String? _safeLocation(String? location) {
  if (location == null) return null;
  if (!location.startsWith('/') || location.startsWith('//')) return null;
  return location;
}

/// Notifies its listeners on every event of a stream.
class StreamListenable extends ChangeNotifier {
  new(Stream<Object?> stream) {
    _subscription = stream.listen((_) => notifyListeners());
  }

  late final StreamSubscription<Object?> _subscription;

  @override
  void dispose() {
    unawaited(_subscription.cancel());
    super.dispose();
  }
}
