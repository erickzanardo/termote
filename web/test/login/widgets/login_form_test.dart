import 'package:bloc_test/bloc_test.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:termote/login/login.dart';

import '../../helpers/helpers.dart';

class MockLoginBloc extends MockBloc<LoginEvent, LoginState>
    implements LoginBloc;

void main() {
  group('LoginForm', () {
    late LoginBloc loginBloc;

    const usernameField = Key('loginForm_username_textField');
    const passwordField = Key('loginForm_password_textField');
    const submitButton = Key('loginForm_submit_button');

    setUp(() {
      loginBloc = MockLoginBloc();
      when(() => loginBloc.state).thenReturn(const LoginState());
    });

    Future<void> pumpForm(WidgetTester tester) => tester.pumpApp(
      Scaffold(
        body: BlocProvider.value(value: loginBloc, child: const LoginForm()),
      ),
    );

    FilledButton button(WidgetTester tester) =>
        tester.widget<FilledButton>(find.byKey(submitButton));

    testWidgets('reports edits to the fields', (tester) async {
      await pumpForm(tester);

      await tester.enterText(find.byKey(usernameField), 'admin');
      await tester.enterText(find.byKey(passwordField), 'secret');

      verify(() => loginBloc.add(const LoginUsernameChanged('admin')));
      verify(() => loginBloc.add(const LoginPasswordChanged('secret')));
    });

    testWidgets('disables submit until both fields are filled', (tester) async {
      await pumpForm(tester);
      expect(button(tester).onPressed, isNull);
    });

    testWidgets('submits with the button', (tester) async {
      when(() => loginBloc.state)
          .thenReturn(const LoginState(username: 'admin', password: 'secret'));
      await pumpForm(tester);

      await tester.tap(find.byKey(submitButton));

      verify(() => loginBloc.add(const LoginSubmitted())).called(1);
    });

    testWidgets('submits from the password field', (tester) async {
      await pumpForm(tester);

      await tester.showKeyboard(find.byKey(passwordField));
      await tester.testTextInput.receiveAction(TextInputAction.done);

      verify(() => loginBloc.add(const LoginSubmitted())).called(1);
    });

    testWidgets('shows progress and locks the form while submitting', (
      tester,
    ) async {
      when(() => loginBloc.state).thenReturn(
        const LoginState(
          username: 'admin',
          password: 'secret',
          status: LoginStatus.inProgress,
        ),
      );
      await pumpForm(tester);

      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(find.bySemanticsLabel('Logging in'), findsOneWidget);
      expect(button(tester).onPressed, isNull);
      expect(
        tester.widget<TextField>(find.byKey(usernameField)).enabled,
        isFalse,
      );
      expect(
        tester.widget<TextField>(find.byKey(passwordField)).enabled,
        isFalse,
      );
    });

    for (final (error, message) in [
      (LoginError.invalidCredentials, 'Invalid username or password.'),
      (LoginError.tooManyAttempts, 'Too many login attempts. Try again later.'),
      (
        LoginError.network,
        'Could not reach the server. Check your connection.',
      ),
      (LoginError.server, 'Something went wrong. Please try again.'),
    ]) {
      testWidgets('shows the $error message', (tester) async {
        when(() => loginBloc.state)
            .thenReturn(LoginState(status: LoginStatus.failure, error: error));
        await pumpForm(tester);
        expect(find.text(message), findsOneWidget);
        expect(
          tester.getSemantics(find.text(message)),
          isSemantics(isLiveRegion: true, label: message),
        );
      });
    }

    testWidgets('shows no error by default', (tester) async {
      await pumpForm(tester);
      expect(find.byKey(const Key('loginForm_error_text')), findsNothing);
    });
  });
}
