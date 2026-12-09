import 'package:authentication_repository/authentication_repository.dart';
import 'package:containers_repository/containers_repository.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:terminal_repository/terminal_repository.dart';
import 'package:termote/app/bloc/app_bloc.dart';
import 'package:termote/app/router/app_router.dart';
import 'package:termote/app/theme/app_theme.dart';
import 'package:termote/home/home.dart';
import 'package:termote/l10n/l10n.dart';

class App extends StatelessWidget {
  const new({
    required this.authenticationRepository,
    required this.containersRepository,
    required this.terminalRepository,
    required this.preferences,
    super.key,
  });

  final AuthenticationRepository authenticationRepository;
  final ContainersRepository containersRepository;
  final TerminalRepository terminalRepository;

  /// Where user settings are kept, in the browser's local storage.
  final SharedPreferencesAsync preferences;

  @override
  Widget build(BuildContext context) {
    return MultiRepositoryProvider(
      providers: [
        RepositoryProvider.value(value: authenticationRepository),
        RepositoryProvider.value(value: containersRepository),
        RepositoryProvider.value(value: terminalRepository),
        RepositoryProvider.value(value: preferences),
      ],
      child: BlocProvider(
        create: (_) =>
            AppBloc(authenticationRepository: authenticationRepository)
              ..add(const AppStarted()),
        child: const AppView(),
      ),
    );
  }
}

class AppView extends StatefulWidget {
  const new({super.key, this.initialLocation = HomePage.path});

  /// The location the router starts at.
  final String initialLocation;

  @override
  State<AppView> createState() => _AppViewState();
}

class _AppViewState extends State<AppView> {
  late final AppBloc _appBloc = context.read<AppBloc>();
  late final StreamListenable _refreshListenable = StreamListenable(
    _appBloc.stream,
  );
  late final GoRouter _router = createAppRouter(
    appBloc: _appBloc,
    refreshListenable: _refreshListenable,
    initialLocation: widget.initialLocation,
  );

  @override
  void dispose() {
    _router.dispose();
    _refreshListenable.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp.router(
      onGenerateTitle: (context) => context.l10n.appTitle,
      theme: AppTheme.light,
      darkTheme: AppTheme.dark,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      routerConfig: _router,
    );
  }
}
