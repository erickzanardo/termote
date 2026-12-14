import 'dart:async';

import 'package:authentication_repository/authentication_repository.dart';
import 'package:bloc_test/bloc_test.dart';
import 'package:containers_repository/containers_repository.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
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

    Future<GoRouter> pumpRouter(
      WidgetTester tester, {
      String initialLocation = HomePage.path,
      TerminalLeaveGuard? terminalLeaveGuard,
    }) async {
      final listenable = StreamListenable(appBloc.stream);
      final router = createAppRouter(
        appBloc: appBloc,
        refreshListenable: listenable,
        initialLocation: initialLocation,
        terminalLeaveGuard: terminalLeaveGuard,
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
      when(() => preferences.getString(any())).thenAnswer((_) async => null);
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
      return router;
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

    group('leaving the terminal page', () {
      late MockBeforeUnloadPrompt beforeUnloadPrompt;
      late TerminalLeaveGuard leaveGuard;
      late List<MethodCall> navigationCalls;

      setUp(() {
        beforeUnloadPrompt = MockBeforeUnloadPrompt();
        leaveGuard = TerminalLeaveGuard(beforeUnloadPrompt: beforeUnloadPrompt);
        navigationCalls = [];
      });

      Future<GoRouter> pumpTerminal(WidgetTester tester) async {
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.navigation,
          (call) async {
            navigationCalls.add(call);
            return null;
          },
        );
        addTearDown(
          () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
            SystemChannels.navigation,
            null,
          ),
        );
        final router = await pumpRouter(
          tester,
          initialLocation: TerminalPage.location('abc123'),
          terminalLeaveGuard: leaveGuard,
        );
        await emit(tester, AuthStatus.authenticated);
        expect(find.byType(TerminalPage), findsOneWidget);
        return router;
      }

      /// What the browser does on its back button: it reports the previous
      /// location.
      Future<void> browserBack(WidgetTester tester) async {
        await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
          SystemChannels.navigation.name,
          SystemChannels.navigation.codec.encodeMethodCall(
            const MethodCall('pushRouteInformation', {
              'location': '/',
              'state': null,
            }),
          ),
          (_) {},
        );
        await tester.pumpAndSettle();
      }

      Finder stayButton() =>
          find.byKey(const Key('leaveTerminalDialog_stay_button'));

      Finder leaveButton() =>
          find.byKey(const Key('leaveTerminalDialog_leave_button'));

      testWidgets('leaves without asking when no shell is connected', (
        tester,
      ) async {
        final router = await pumpTerminal(tester);

        router.go(HomePage.path);
        await tester.pumpAndSettle();

        expect(find.byType(LeaveTerminalDialog), findsNothing);
        expect(find.byType(HomePage), findsOneWidget);
      });

      testWidgets('stays on Stay while a shell is connected', (tester) async {
        final router = await pumpTerminal(tester);
        leaveGuard.setConnected(Object(), connected: true);

        router.go(HomePage.path);
        await tester.pumpAndSettle();
        expect(find.byType(LeaveTerminalDialog), findsOneWidget);
        await tester.tap(stayButton());
        await tester.pumpAndSettle();

        expect(find.byType(TerminalPage), findsOneWidget);
        expect(find.byType(HomePage, skipOffstage: false), findsOneWidget);
        expect(
          router.routerDelegate.currentConfiguration.uri.path,
          equals('/containers/abc123/terminal'),
        );
      });

      testWidgets('leaves on Leave while a shell is connected', (tester) async {
        final router = await pumpTerminal(tester);
        leaveGuard.setConnected(Object(), connected: true);

        router.go(HomePage.path);
        await tester.pumpAndSettle();
        await tester.tap(leaveButton());
        await tester.pumpAndSettle();

        expect(find.byType(TerminalPage), findsNothing);
        expect(find.byType(HomePage), findsOneWidget);
      });

      testWidgets('asks on the browser back button', (tester) async {
        await pumpTerminal(tester);
        leaveGuard.setConnected(Object(), connected: true);

        await browserBack(tester);
        expect(find.byType(LeaveTerminalDialog), findsOneWidget);
        navigationCalls.clear();
        await tester.tap(stayButton());
        await tester.pumpAndSettle();

        expect(find.byType(TerminalPage), findsOneWidget);
        // The terminal location goes back to the browser.
        final update = navigationCalls.singleWhere(
          (call) => call.method == 'routeInformationUpdated',
        );
        expect(
          (update.arguments as Map)['uri'],
          equals('/containers/abc123/terminal'),
        );
      });

      testWidgets('leaves on the browser back button on Leave', (tester) async {
        await pumpTerminal(tester);
        leaveGuard.setConnected(Object(), connected: true);

        await browserBack(tester);
        await tester.tap(leaveButton());
        await tester.pumpAndSettle();

        expect(find.byType(TerminalPage), findsNothing);
        expect(find.byType(HomePage), findsOneWidget);
      });

      testWidgets('asks before a logout leaves the page', (tester) async {
        await pumpTerminal(tester);
        leaveGuard.setConnected(Object(), connected: true);

        await emit(tester, AuthStatus.unauthenticated);
        expect(find.byType(LeaveTerminalDialog), findsOneWidget);
        await tester.tap(leaveButton());
        await tester.pumpAndSettle();

        expect(find.byType(LoginPage), findsOneWidget);
      });
    });
  });
}
