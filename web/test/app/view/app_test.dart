import 'dart:async';

import 'package:authentication_repository/authentication_repository.dart';
import 'package:containers_repository/containers_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:termote/app/app.dart';
import 'package:termote/home/home.dart';
import 'package:termote/login/login.dart';

import '../../helpers/helpers.dart';

void main() {
  group('App', () {
    late AuthenticationRepository authenticationRepository;
    late ContainersRepository containersRepository;
    late StreamController<AuthStatus> statusController;

    setUp(() {
      authenticationRepository = MockAuthenticationRepository();
      containersRepository = MockContainersRepository();
      when(containersRepository.listContainers).thenAnswer((_) async => []);
      statusController = StreamController<AuthStatus>.broadcast();
      when(() => authenticationRepository.status)
          .thenAnswer((_) => statusController.stream);
      when(() => authenticationRepository.restoreSession())
          .thenAnswer((_) async {});
      when(() => authenticationRepository.logOut()).thenAnswer((_) async {
        statusController.add(AuthStatus.unauthenticated);
      });
    });

    tearDown(() => statusController.close());

    testWidgets('restores the session behind a splash page', (tester) async {
      await tester.pumpWidget(
        App(
          authenticationRepository: authenticationRepository,
          containersRepository: containersRepository,
          terminalRepository: MockTerminalRepository(),
          preferences: MockSharedPreferencesAsync(),
        ),
      );
      await tester.pump();

      expect(find.byType(SplashPage), findsOneWidget);
      verify(() => authenticationRepository.restoreSession()).called(1);
    });

    testWidgets('shows the login page when unauthenticated', (tester) async {
      await tester.pumpWidget(
        App(
          authenticationRepository: authenticationRepository,
          containersRepository: containersRepository,
          terminalRepository: MockTerminalRepository(),
          preferences: MockSharedPreferencesAsync(),
        ),
      );
      await tester.pump();

      statusController.add(AuthStatus.unauthenticated);
      await tester.pumpAndSettle();

      expect(find.byType(LoginPage), findsOneWidget);
    });

    testWidgets('logs out from the home page', (tester) async {
      await tester.pumpWidget(
        App(
          authenticationRepository: authenticationRepository,
          containersRepository: containersRepository,
          terminalRepository: MockTerminalRepository(),
          preferences: MockSharedPreferencesAsync(),
        ),
      );
      await tester.pump();

      statusController.add(AuthStatus.authenticated);
      await tester.pumpAndSettle();
      expect(find.byType(HomePage), findsOneWidget);

      await tester.tap(find.byType(LogoutButton));
      await tester.pumpAndSettle();

      verify(() => authenticationRepository.logOut()).called(1);
      expect(find.byType(LoginPage), findsOneWidget);
    });
  });
}
