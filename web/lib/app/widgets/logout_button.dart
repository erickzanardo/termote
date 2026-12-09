import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:termote/app/bloc/app_bloc.dart';
import 'package:termote/l10n/l10n.dart';

/// Signs the user out through the [AppBloc], and tells them when that fails.
class LogoutButton extends StatelessWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocListener<AppBloc, AppState>(
      listenWhen: (previous, current) =>
          !previous.logoutFailed && current.logoutFailed,
      listener: (context, state) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(content: Text(context.l10n.logoutFailedMessage)),
          );
      },
      child: IconButton(
        tooltip: context.l10n.logoutButtonTooltip,
        icon: const Icon(Icons.logout),
        onPressed: () =>
            context.read<AppBloc>().add(const AppLogoutRequested()),
      ),
    );
  }
}
