import 'package:containers_repository/containers_repository.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart' hide Container;
import 'package:termote/app/widgets/logout_button.dart';
import 'package:termote/home/bloc/containers_bloc.dart';
import 'package:termote/home/widgets/containers_error_text.dart';
import 'package:termote/home/widgets/containers_list.dart';
import 'package:termote/home/widgets/create_container_dialog.dart';
import 'package:termote/l10n/l10n.dart';

class HomePage extends StatelessWidget {
  const new({super.key});

  static const path = '/';

  @override
  Widget build(BuildContext context) {
    return BlocProvider(
      create: (context) => ContainersBloc(
        containersRepository: context.read<ContainersRepository>(),
      )..add(const ContainersRequested()),
      child: const HomeView(),
    );
  }
}

class HomeView extends StatelessWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return BlocListener<ContainersBloc, ContainersState>(
      listenWhen: (previous, current) =>
          previous.actionError != current.actionError &&
          current.actionError != null,
      listener: (context, state) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(content: ContainersErrorText(state.actionError!)),
          );
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(l10n.homePageTitle),
          actions: [
            IconButton(
              key: const Key('homeView_refresh_iconButton'),
              tooltip: l10n.homeRefreshButtonTooltip,
              icon: const Icon(Icons.refresh),
              onPressed: () => context.read<ContainersBloc>().add(
                const ContainersRequested(),
              ),
            ),
            const LogoutButton(),
          ],
        ),
        floatingActionButton: FloatingActionButton.extended(
          key: const Key('homeView_create_fab'),
          icon: const Icon(Icons.add),
          label: Text(l10n.homeCreateContainerButton),
          onPressed: () async {
            final bloc = context.read<ContainersBloc>();
            final created = await showCreateContainerDialog(context);
            if (created != null) bloc.add(const ContainersRequested());
          },
        ),
        body: const ContainersList(),
      ),
    );
  }
}
