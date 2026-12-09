import 'dart:async';

import 'package:authentication_repository/authentication_repository.dart';
import 'package:bloc_test/bloc_test.dart';
import 'package:containers_repository/containers_repository.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:terminal_repository/terminal_repository.dart';
import 'package:termote/app/app.dart';
import 'package:termote/home/home.dart';
import 'package:termote/l10n/l10n.dart';
import 'package:termote/login/login.dart';
import 'package:termote/terminal/terminal.dart';

import '../../helpers/helpers.dart';

void main() {
  group('redirectFor', () {
    Uri uri(String location) => Uri.parse(location);

    group('when unknown', () {
      const status = AuthStatus.unknown;

      test('stays on the splash page', () {
        expect(redirectFor(status, uri('/splash?from=/x')), isNull);
      });

      test('sends home to the splash page', () {
        expect(redirectFor(status, uri('/')), equals('/splash'));
      });

      test('sends other pages to the splash page, keeping them', () {
        expect(
          redirectFor(status, uri('/containers/a/terminal')),
          equals('/splash?from=%2Fcontainers%2Fa%2Fterminal'),
        );
      });

      test('sends the login page to the splash page, keeping from', () {
        expect(
          redirectFor(status, uri('/login?from=/containers/a/terminal')),
          equals('/splash?from=%2Fcontainers%2Fa%2Fterminal'),
        );
      });
    });

    group('when unauthenticated', () {
      const status = AuthStatus.unauthenticated;

      test('stays on the login page', () {
        expect(redirectFor(status, uri('/login')), isNull);
      });

      test('sends home to the login page', () {
        expect(redirectFor(status, uri('/')), equals('/login'));
      });

      test('sends other pages to the login page, keeping them', () {
        expect(
          redirectFor(status, uri('/containers/a/terminal')),
          equals('/login?from=%2Fcontainers%2Fa%2Fterminal'),
        );
      });

      test('sends the splash page to the login page, keeping from', () {
        expect(
          redirectFor(status, uri('/splash?from=/containers/a/terminal')),
          equals('/login?from=%2Fcontainers%2Fa%2Fterminal'),
        );
      });
    });

    group('when authenticated', () {
      const status = AuthStatus.authenticated;

      test('stays on app pages', () {
        expect(redirectFor(status, uri('/')), isNull);
        expect(redirectFor(status, uri('/containers/a/terminal')), isNull);
      });

      test('sends the login and splash pages home', () {
        expect(redirectFor(status, uri('/login')), equals('/'));
        expect(redirectFor(status, uri('/splash')), equals('/'));
      });

      test('sends the login and splash pages to from', () {
        expect(
          redirectFor(status, uri('/login?from=/containers/a/terminal')),
          equals('/containers/a/terminal'),
        );
        expect(
          redirectFor(status, uri('/splash?from=/containers/a/terminal')),
          equals('/containers/a/terminal'),
        );
      });

      test('ignores a from that is not an app location', () {
        expect(
          redirectFor(status, uri('/login?from=https://evil.test')),
          equals('/'),
        );
        expect(
          redirectFor(status, uri('/login?from=//evil.test')),
          equals('/'),
        );
      });
    });
  });

  group('StreamListenable', () {
    test('notifies on every event until disposed', () async {
      final controller = StreamController<int>();
      final listenable = StreamListenable(controller.stream);
      var notifications = 0;
      listenable.addListener(() => notifications++);

      controller
        ..add(1)
        ..add(2);
      await Future<void>.delayed(Duration.zero);
      expect(notifications, equals(2));

      listenable.dispose();
      expect(controller.hasListener, isFalse);
      await controller.close();
    });
  });

  group('createAppRouter', () {
    late MockAppBloc appBloc;
    late StreamController<AppState> states;

    setUp(() {
      appBloc = MockAppBloc();
      states = StreamController<AppState>();
      whenListen(appBloc, states.stream, initialState: const AppState());
    });

    tearDown(() => states.close());

    Future<void> pumpRouter(
      WidgetTester tester, {
      String initialLocation = HomePage.path,
    }) async {
      final listenable = StreamListenable(appBloc.stream);
      final router = createAppRouter(
        appBloc: appBloc,
        refreshListenable: listenable,
        initialLocation: initialLocation,
      );
      addTearDown(() {
        router.dispose();
        listenable.dispose();
      });
      final containersRepository = MockContainersRepository();
      when(containersRepository.listContainers).thenAnswer((_) async => []);
      final terminalRepository = MockTerminalRepository();
      when(
        () => terminalRepository.openSession(
          any(),
          cols: any(named: 'cols'),
          rows: any(named: 'rows'),
        ),
        // Settles without the endless connecting progress indicator.
      ).thenThrow(const TerminalConnectionFailure('refused'));
      final preferences = MockSharedPreferencesAsync();
      when(() => preferences.getBool(any())).thenAnswer((_) async => null);
      await tester.pumpWidget(
        MultiRepositoryProvider(
          providers: [
            RepositoryProvider<AuthenticationRepository>.value(
              value: MockAuthenticationRepository(),
            ),
            RepositoryProvider<ContainersRepository>.value(
              value: containersRepository,
            ),
            RepositoryProvider<TerminalRepository>.value(
              value: terminalRepository,
            ),
            RepositoryProvider<SharedPreferencesAsync>.value(
              value: preferences,
            ),
          ],
          child: BlocProvider<AppBloc>.value(
            value: appBloc,
            child: MaterialApp.router(
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              routerConfig: router,
            ),
          ),
        ),
      );
      await tester.pump();
    }

    Future<void> emit(WidgetTester tester, AuthStatus status) async {
      states.add(AppState(status: status));
      await tester.pumpAndSettle();
    }

    testWidgets('shows the splash page while the status is unknown', (
      tester,
    ) async {
      await pumpRouter(tester);
      expect(find.byType(SplashPage), findsOneWidget);
    });

    testWidgets('follows the status changes', (tester) async {
      await pumpRouter(tester);

      await emit(tester, AuthStatus.unauthenticated);
      expect(find.byType(LoginPage), findsOneWidget);

      await emit(tester, AuthStatus.authenticated);
      expect(find.byType(HomePage), findsOneWidget);

      await emit(tester, AuthStatus.unauthenticated);
      expect(find.byType(LoginPage), findsOneWidget);
    });

    testWidgets('returns to the requested page once authenticated', (
      tester,
    ) async {
      await pumpRouter(
        tester,
        initialLocation: TerminalPage.location('abc123', name: 'alpha'),
      );
      expect(find.byType(SplashPage), findsOneWidget);

      await emit(tester, AuthStatus.unauthenticated);
      expect(find.byType(LoginPage), findsOneWidget);

      await emit(tester, AuthStatus.authenticated);
      final page = tester.widget<TerminalPage>(find.byType(TerminalPage));
      expect(page.containerId, equals('abc123'));
      expect(page.containerName, equals('alpha'));
    });
  });
}
