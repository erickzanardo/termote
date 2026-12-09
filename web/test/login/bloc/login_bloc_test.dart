import 'package:authentication_repository/authentication_repository.dart';
import 'package:bloc_test/bloc_test.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:termote/login/login.dart';

import '../../helpers/helpers.dart';

void main() {
  group('LoginBloc', () {
    late AuthenticationRepository authenticationRepository;

    setUp(() {
      authenticationRepository = MockAuthenticationRepository();
      when(
        () => authenticationRepository.logIn(
          username: any(named: 'username'),
          password: any(named: 'password'),
        ),
      ).thenAnswer((_) async {});
    });

    LoginBloc buildBloc() =>
        LoginBloc(authenticationRepository: authenticationRepository);

    const filled = LoginState(username: 'admin', password: 'secret');

    test('initial state is empty', () {
      expect(buildBloc().state, equals(const LoginState()));
    });

    blocTest<LoginBloc, LoginState>(
      'updates the username',
      build: buildBloc,
      act: (bloc) => bloc.add(const LoginUsernameChanged('admin')),
      expect: () => const [LoginState(username: 'admin')],
    );

    blocTest<LoginBloc, LoginState>(
      'updates the password',
      build: buildBloc,
      act: (bloc) => bloc.add(const LoginPasswordChanged('secret')),
      expect: () => const [LoginState(password: 'secret')],
    );

    blocTest<LoginBloc, LoginState>(
      'editing a field clears the previous error',
      build: buildBloc,
      seed: () => const LoginState(
        username: 'admin',
        password: 'wrong',
        status: LoginStatus.failure,
        error: LoginError.invalidCredentials,
      ),
      act: (bloc) => bloc.add(const LoginPasswordChanged('secret')),
      expect: () => const [filled],
    );

    blocTest<LoginBloc, LoginState>(
      'ignores a submission with empty fields',
      build: buildBloc,
      seed: () => const LoginState(username: 'admin'),
      act: (bloc) => bloc.add(const LoginSubmitted()),
      expect: () => const <LoginState>[],
      verify: (_) {
        verifyNever(
          () => authenticationRepository.logIn(
            username: any(named: 'username'),
            password: any(named: 'password'),
          ),
        );
      },
    );

    blocTest<LoginBloc, LoginState>(
      'ignores a submission while one is in progress',
      build: buildBloc,
      seed: () => const LoginState(
        username: 'admin',
        password: 'secret',
        status: LoginStatus.inProgress,
      ),
      act: (bloc) => bloc.add(const LoginSubmitted()),
      expect: () => const <LoginState>[],
    );

    blocTest<LoginBloc, LoginState>(
      'logs in with the entered credentials',
      build: buildBloc,
      seed: () => filled,
      act: (bloc) => bloc.add(const LoginSubmitted()),
      expect: () => [
        filled.copyWith(status: LoginStatus.inProgress),
        filled.copyWith(status: LoginStatus.success),
      ],
      verify: (_) {
        verify(
          () => authenticationRepository.logIn(
            username: 'admin',
            password: 'secret',
          ),
        ).called(1);
      },
    );

    for (final (failure, error) in [
      (const InvalidCredentialsFailure('e'), LoginError.invalidCredentials),
      (const TooManyAttemptsFailure('e'), LoginError.tooManyAttempts),
      (const NetworkFailure('e'), LoginError.network),
      (const ServerFailure('e'), LoginError.server),
    ]) {
      blocTest<LoginBloc, LoginState>(
        'fails with $error on $failure',
        setUp: () {
          when(
            () => authenticationRepository.logIn(
              username: any(named: 'username'),
              password: any(named: 'password'),
            ),
          ).thenThrow(failure);
        },
        build: buildBloc,
        seed: () => filled,
        act: (bloc) => bloc.add(const LoginSubmitted()),
        expect: () => [
          filled.copyWith(status: LoginStatus.inProgress),
          filled.copyWith(status: LoginStatus.failure, error: () => error),
        ],
      );
    }
  });

  group('LoginState', () {
    test('canSubmit requires both fields and no pending submission', () {
      expect(const LoginState().canSubmit, isFalse);
      expect(const LoginState(username: 'a').canSubmit, isFalse);
      expect(const LoginState(password: 'b').canSubmit, isFalse);
      expect(const LoginState(username: 'a', password: 'b').canSubmit, isTrue);
      expect(
        const LoginState(
          username: 'a',
          password: 'b',
          status: LoginStatus.success,
        ).canSubmit,
        isFalse,
      );
    });
  });

  group('LoginEvent', () {
    test('supports value equality', () {
      expect(
        const LoginUsernameChanged('a'),
        equals(const LoginUsernameChanged('a')),
      );
      expect(
        const LoginPasswordChanged('a'),
        equals(const LoginPasswordChanged('a')),
      );
      // Distinct instances, so equality goes through props.
      // ignore: prefer_const_constructors
      expect(LoginSubmitted(), equals(LoginSubmitted()));
    });
  });
}
