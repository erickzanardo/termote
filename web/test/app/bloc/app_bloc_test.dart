import 'dart:async';

import 'package:authentication_repository/authentication_repository.dart';
import 'package:bloc_test/bloc_test.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:termote/app/app.dart';

import '../../helpers/helpers.dart';

void main() {
  group('AppBloc', () {
    late AuthenticationRepository authenticationRepository;
    late StreamController<AuthStatus> statusController;

    setUp(() {
      authenticationRepository = MockAuthenticationRepository();
      statusController = StreamController<AuthStatus>.broadcast();
      when(() => authenticationRepository.status)
          .thenAnswer((_) => statusController.stream);
      when(() => authenticationRepository.restoreSession())
          .thenAnswer((_) async {});
      when(() => authenticationRepository.logOut()).thenAnswer((_) async {});
    });

    tearDown(() => statusController.close());

    AppBloc buildBloc() =>
        AppBloc(authenticationRepository: authenticationRepository);

    test('initial state is unknown', () {
      expect(buildBloc().state, equals(const AppState()));
      expect(const AppState().status, equals(AuthStatus.unknown));
    });

    group('AppStarted', () {
      blocTest<AppBloc, AppState>(
        'restores the session and follows the status',
        build: buildBloc,
        act: (bloc) async {
          bloc.add(const AppStarted());
          await Future<void>.delayed(Duration.zero);
          statusController
            ..add(AuthStatus.unauthenticated)
            ..add(AuthStatus.authenticated);
        },
        expect: () => const [
          AppState(status: AuthStatus.unauthenticated),
          AppState(status: AuthStatus.authenticated),
        ],
        verify: (_) {
          verify(() => authenticationRepository.restoreSession()).called(1);
        },
      );

      blocTest<AppBloc, AppState>(
        'reports a failure to restore the session',
        setUp: () {
          when(() => authenticationRepository.restoreSession())
              .thenThrow(const NetworkFailure('offline'));
        },
        build: buildBloc,
        act: (bloc) => bloc.add(const AppStarted()),
        errors: () => [isA<NetworkFailure>()],
      );

      test('does not report a failure after closing', () async {
        final completer = Completer<void>();
        when(() => authenticationRepository.restoreSession())
            .thenAnswer((_) => completer.future);
        final bloc = buildBloc()..add(const AppStarted());
        await Future<void>.delayed(Duration.zero);
        await bloc.close();
        completer.completeError(const NetworkFailure('offline'));
        await Future<void>.delayed(Duration.zero);
        expect(bloc.isClosed, isTrue);
      });
    });

    group('AppLogoutRequested', () {
      blocTest<AppBloc, AppState>(
        'logs out',
        build: buildBloc,
        act: (bloc) => bloc.add(const AppLogoutRequested()),
        expect: () => const <AppState>[],
        verify: (_) {
          verify(() => authenticationRepository.logOut()).called(1);
        },
      );

      blocTest<AppBloc, AppState>(
        'reports a failure to log out',
        setUp: () {
          when(() => authenticationRepository.logOut())
              .thenThrow(const NetworkFailure('offline'));
        },
        build: buildBloc,
        act: (bloc) => bloc.add(const AppLogoutRequested()),
        expect: () => const [AppState(logoutFailed: true)],
        errors: () => [isA<NetworkFailure>()],
      );

      blocTest<AppBloc, AppState>(
        'reports a repeated failure to log out again',
        setUp: () {
          when(() => authenticationRepository.logOut())
              .thenThrow(const NetworkFailure('offline'));
        },
        build: buildBloc,
        seed: () => const AppState(
          status: AuthStatus.authenticated,
          logoutFailed: true,
        ),
        act: (bloc) => bloc.add(const AppLogoutRequested()),
        expect: () => const [
          AppState(status: AuthStatus.authenticated),
          AppState(status: AuthStatus.authenticated, logoutFailed: true),
        ],
      );

      blocTest<AppBloc, AppState>(
        'clears a previous failure on a status change',
        build: buildBloc,
        seed: () => const AppState(
          status: AuthStatus.authenticated,
          logoutFailed: true,
        ),
        act: (bloc) async {
          bloc.add(const AppStarted());
          await Future<void>.delayed(Duration.zero);
          statusController.add(AuthStatus.unauthenticated);
        },
        expect: () => const [AppState(status: AuthStatus.unauthenticated)],
      );
    });
  });

  group('AppEvent', () {
    test('supports value equality', () {
      // Distinct instances, so equality goes through props.
      // ignore: prefer_const_constructors
      expect(AppStarted(), equals(AppStarted()));
      // Distinct instances, so equality goes through props.
      // ignore: prefer_const_constructors
      expect(AppLogoutRequested(), equals(AppLogoutRequested()));
    });
  });
}
