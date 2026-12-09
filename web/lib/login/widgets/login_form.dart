import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:termote/l10n/l10n.dart';
import 'package:termote/login/bloc/login_bloc.dart';

class LoginForm extends StatelessWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final bloc = context.read<LoginBloc>();
    final inProgress = context.select<LoginBloc, bool>(
      (bloc) => bloc.state.status == LoginStatus.inProgress,
    );

    return AutofillGroup(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            key: const Key('loginForm_username_textField'),
            enabled: !inProgress,
            autofocus: true,
            autofillHints: const [AutofillHints.username],
            textInputAction: TextInputAction.next,
            decoration: InputDecoration(labelText: l10n.loginUsernameLabel),
            onChanged: (value) => bloc.add(LoginUsernameChanged(value)),
          ),
          const SizedBox(height: 16),
          TextField(
            key: const Key('loginForm_password_textField'),
            enabled: !inProgress,
            obscureText: true,
            autofillHints: const [AutofillHints.password],
            textInputAction: TextInputAction.done,
            decoration: InputDecoration(labelText: l10n.loginPasswordLabel),
            onChanged: (value) => bloc.add(LoginPasswordChanged(value)),
            onSubmitted: (_) => bloc.add(const LoginSubmitted()),
          ),
          const SizedBox(height: 16),
          const _LoginErrorText(),
          const SizedBox(height: 8),
          const _SubmitButton(),
        ],
      ),
    );
  }
}

class _LoginErrorText extends StatelessWidget {
  const new();

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final error = context.select<LoginBloc, LoginError?>(
      (bloc) => bloc.state.error,
    );
    if (error == null) return const SizedBox.shrink();

    // A live region, so screen readers announce the error when it appears.
    return Semantics(
      liveRegion: true,
      child: Text(
        switch (error) {
          LoginError.invalidCredentials => l10n.loginInvalidCredentialsError,
          LoginError.tooManyAttempts => l10n.loginTooManyAttemptsError,
          LoginError.network => l10n.loginNetworkError,
          LoginError.server => l10n.loginServerError,
        },
        key: const Key('loginForm_error_text'),
        style: TextStyle(color: Theme.of(context).colorScheme.error),
      ),
    );
  }
}

class _SubmitButton extends StatelessWidget {
  const new();

  @override
  Widget build(BuildContext context) {
    final canSubmit = context.select<LoginBloc, bool>(
      (bloc) => bloc.state.canSubmit,
    );
    final inProgress = context.select<LoginBloc, bool>(
      (bloc) => bloc.state.status == LoginStatus.inProgress,
    );

    return FilledButton(
      key: const Key('loginForm_submit_button'),
      onPressed: canSubmit
          ? () => context.read<LoginBloc>().add(const LoginSubmitted())
          : null,
      child: inProgress
          ? SizedBox.square(
              dimension: 20,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                semanticsLabel: context.l10n.loginInProgressLabel,
              ),
            )
          : Text(context.l10n.loginSubmitButton),
    );
  }
}
