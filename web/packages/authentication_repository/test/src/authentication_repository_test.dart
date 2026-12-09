import 'dart:async';

import 'package:authentication_repository/authentication_repository.dart';
import 'package:mocktail/mocktail.dart';
import 'package:termote_api_client/termote_api_client.dart';
import 'package:test/test.dart';

class _MockTermoteApiClient extends Mock implements TermoteApiClient;

void main() {
  group(AuthenticationRepository, () {
    const username = 'alice';
    const password = 'secret';
    const user = User(username: username);

    late TermoteApiClient apiClient;
    late StreamController<void> sessionExpired;
    late AuthenticationRepository repository;

    setUp(() {
      apiClient = _MockTermoteApiClient();
      sessionExpired = StreamController<void>.broadcast();
      when(() => apiClient.sessionExpired)
          .thenAnswer((_) => sessionExpired.stream);
      repository = AuthenticationRepository(apiClient: apiClient);
    });

    tearDown(() async {
      await repository.dispose();
      await sessionExpired.close();
    });

    void stubLogin() {
      when(() => apiClient.login(username: username, password: password))
          .thenAnswer((_) async {});
    }

    void stubMe() {
      when(() => apiClient.me())
          .thenAnswer((_) async => const AuthUser(username: username));
    }

    Future<void> logIn() =>
        repository.logIn(username: username, password: password);

    test('starts unknown with no user', () {
      expect(repository.currentStatus, equals(AuthStatus.unknown));
      expect(repository.currentUser, isNull);
    });

    group('status', () {
      test('emits the current status on listen', () async {
        await expectLater(repository.status, emits(AuthStatus.unknown));
      });

      test('emits status changes', () async {
        stubLogin();
        when(() => apiClient.logout()).thenAnswer((_) async {});

        final expectation = expectLater(
          repository.status,
          emitsInOrder([
            AuthStatus.unknown,
            AuthStatus.authenticated,
            AuthStatus.unauthenticated,
            emitsDone,
          ]),
        );

        await logIn();
        await repository.logOut();
        await repository.dispose();
        await expectation;
      });

      test('does not emit when the status does not change', () async {
        stubLogin();

        final expectation = expectLater(
          repository.status,
          emitsInOrder([
            AuthStatus.unknown,
            AuthStatus.authenticated,
            emitsDone,
          ]),
        );

        await logIn();
        await logIn();
        await repository.dispose();
        await expectation;
      });

      test('emits the latest status to late listeners', () async {
        stubLogin();
        await logIn();
        await expectLater(repository.status, emits(AuthStatus.authenticated));
      });
    });

    group('restoreSession', () {
      test('authenticates when the session is valid', () async {
        stubMe();

        await repository.restoreSession();

        expect(repository.currentStatus, equals(AuthStatus.authenticated));
        expect(repository.currentUser, equals(user));
        verify(() => apiClient.me()).called(1);
      });

      test('unauthenticates when there is no valid session', () async {
        when(() => apiClient.me()).thenThrow(const UnauthorizedException());

        await repository.restoreSession();

        expect(repository.currentStatus, equals(AuthStatus.unauthenticated));
        expect(repository.currentUser, isNull);
      });

      final failures =
          <TermoteApiException, TypeMatcher<AuthenticationFailure>>{
            NetworkException(Exception('offline')): isA<NetworkFailure>(),
            const ServerException(statusCode: 500): isA<ServerFailure>(),
            const MalformedResponseException(FormatException()):
                isA<ServerFailure>(),
            const TooManyRequestsException(): isA<TooManyAttemptsFailure>(),
          };

      for (final MapEntry(key: exception, value: matcher) in failures.entries) {
        test(
          'unauthenticates and throws on ${exception.runtimeType}',
          () async {
            when(() => apiClient.me()).thenThrow(exception);

            await expectLater(
              repository.restoreSession(),
              throwsA(matcher.having((f) => f.error, 'error', exception)),
            );
            expect(
              repository.currentStatus,
              equals(AuthStatus.unauthenticated),
            );
            expect(repository.currentUser, isNull);
          },
        );
      }
    });

    group('logIn', () {
      test('authenticates on success', () async {
        stubLogin();

        await logIn();

        expect(repository.currentStatus, equals(AuthStatus.authenticated));
        expect(repository.currentUser, equals(user));
        verify(() => apiClient.login(username: username, password: password))
            .called(1);
      });

      final failures =
          <TermoteApiException, TypeMatcher<AuthenticationFailure>>{
            const UnauthorizedException(): isA<InvalidCredentialsFailure>(),
            const TooManyRequestsException(): isA<TooManyAttemptsFailure>(),
            NetworkException(Exception('offline')): isA<NetworkFailure>(),
            const ServerException(statusCode: 500): isA<ServerFailure>(),
            const MalformedResponseException(FormatException()):
                isA<ServerFailure>(),
          };

      for (final MapEntry(key: exception, value: matcher) in failures.entries) {
        test(
          'throws and keeps the status on ${exception.runtimeType}',
          () async {
            when(() => apiClient.login(username: username, password: password))
                .thenThrow(exception);

            await expectLater(
              logIn(),
              throwsA(matcher.having((f) => f.error, 'error', exception)),
            );
            expect(repository.currentStatus, equals(AuthStatus.unknown));
            expect(repository.currentUser, isNull);
          },
        );
      }
    });

    group('logOut', () {
      setUp(() async {
        stubLogin();
        await logIn();
      });

      test('unauthenticates on success', () async {
        when(() => apiClient.logout()).thenAnswer((_) async {});

        await repository.logOut();

        expect(repository.currentStatus, equals(AuthStatus.unauthenticated));
        expect(repository.currentUser, isNull);
        verify(() => apiClient.logout()).called(1);
      });

      test('unauthenticates when the session already expired', () async {
        when(() => apiClient.logout()).thenThrow(const UnauthorizedException());

        await repository.logOut();

        expect(repository.currentStatus, equals(AuthStatus.unauthenticated));
        expect(repository.currentUser, isNull);
      });

      final failures =
          <TermoteApiException, TypeMatcher<AuthenticationFailure>>{
            NetworkException(Exception('offline')): isA<NetworkFailure>(),
            const ServerException(statusCode: 500): isA<ServerFailure>(),
            const TooManyRequestsException(): isA<TooManyAttemptsFailure>(),
          };

      for (final MapEntry(key: exception, value: matcher) in failures.entries) {
        test(
          'throws and stays authenticated on ${exception.runtimeType}',
          () async {
            when(() => apiClient.logout()).thenThrow(exception);

            await expectLater(
              repository.logOut(),
              throwsA(matcher.having((f) => f.error, 'error', exception)),
            );
            expect(repository.currentStatus, equals(AuthStatus.authenticated));
            expect(repository.currentUser, equals(user));
          },
        );
      }
    });

    group('session expiry', () {
      test('signs the user out when the api reports it', () async {
        stubLogin();
        await logIn();

        final expectation = expectLater(
          repository.status,
          emitsInOrder([AuthStatus.authenticated, AuthStatus.unauthenticated]),
        );
        sessionExpired.add(null);
        await expectation;
        expect(repository.currentStatus, equals(AuthStatus.unauthenticated));
        expect(repository.currentUser, isNull);
      });

      test('stops listening once disposed', () async {
        await repository.dispose();
        expect(sessionExpired.hasListener, isFalse);
      });
    });
  });
}
