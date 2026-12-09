import 'package:authentication_repository/authentication_repository.dart';
import 'package:bloc_test/bloc_test.dart';
import 'package:containers_repository/containers_repository.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:terminal_repository/terminal_repository.dart';
import 'package:termote/app/app.dart';
import 'package:termote/l10n/l10n.dart';

class MockAuthenticationRepository extends Mock
    implements AuthenticationRepository;

class MockContainersRepository extends Mock implements ContainersRepository;

class MockTerminalRepository extends Mock implements TerminalRepository;

class MockSharedPreferencesAsync extends Mock implements SharedPreferencesAsync;

class MockAppBloc extends MockBloc<AppEvent, AppState> implements AppBloc;

class MockGoRouter extends Mock implements GoRouter;

extension PumpApp on WidgetTester {
  Future<void> pumpApp(
    Widget widget, {
    AuthenticationRepository? authenticationRepository,
    ContainersRepository? containersRepository,
    TerminalRepository? terminalRepository,
    SharedPreferencesAsync? preferences,
    AppBloc? appBloc,
    GoRouter? goRouter,
  }) {
    final home = goRouter == null
        ? widget
        : InheritedGoRouter(goRouter: goRouter, child: widget);
    return pumpWidget(
      MultiRepositoryProvider(
        providers: [
          RepositoryProvider.value(
            value: authenticationRepository ?? MockAuthenticationRepository(),
          ),
          RepositoryProvider.value(
            value: containersRepository ?? MockContainersRepository(),
          ),
          RepositoryProvider.value(
            value: terminalRepository ?? MockTerminalRepository(),
          ),
          RepositoryProvider.value(
            value: preferences ?? MockSharedPreferencesAsync(),
          ),
        ],
        child: BlocProvider.value(
          value: appBloc ?? _defaultAppBloc(),
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: home,
          ),
        ),
      ),
    );
  }
}

AppBloc _defaultAppBloc() {
  final appBloc = MockAppBloc();
  when(() => appBloc.state).thenReturn(const AppState());
  return appBloc;
}
