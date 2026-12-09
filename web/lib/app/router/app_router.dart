import 'package:go_router/go_router.dart';
import 'package:termote/home/home.dart';
import 'package:termote/login/login.dart';
import 'package:termote/terminal/terminal.dart';

/// Creates the app's [GoRouter].
///
/// Routes are placeholders for now; auth-driven redirects come with the
/// `AppBloc`.
GoRouter createAppRouter({String initialLocation = HomePage.path}) {
  return GoRouter(
    initialLocation: initialLocation,
    routes: [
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
            builder: (context, state) =>
                TerminalPage(containerId: state.pathParameters['id']!),
          ),
        ],
      ),
    ],
  );
}
