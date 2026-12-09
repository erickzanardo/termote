import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:termote/home/bloc/containers_bloc.dart';
import 'package:termote/home/widgets/container_tile.dart';
import 'package:termote/home/widgets/containers_error_text.dart';
import 'package:termote/l10n/l10n.dart';

/// The containers, or the loading, empty or error state in their place.
class ContainersList extends StatelessWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final state = context.watch<ContainersBloc>().state;

    if (state.status == ContainersStatus.failure) {
      return _CenteredMessage(
        key: const Key('containersList_error'),
        children: [
          Semantics(
            liveRegion: true,
            child: ContainersErrorText(
              state.loadError!,
              textAlign: TextAlign.center,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ),
          const SizedBox(height: 16),
          FilledButton.tonal(
            key: const Key('containersList_retry_button'),
            onPressed: () =>
                context.read<ContainersBloc>().add(const ContainersRequested()),
            child: Text(l10n.containersRetryButton),
          ),
        ],
      );
    }

    final loading =
        state.status == ContainersStatus.initial ||
        state.status == ContainersStatus.loading;
    if (state.containers.isEmpty) {
      return loading
          ? Center(
              child: CircularProgressIndicator(
                semanticsLabel: l10n.containersLoadingLabel,
              ),
            )
          : _CenteredMessage(
              key: const Key('containersList_empty'),
              children: [
                Text(l10n.containersEmptyMessage, textAlign: TextAlign.center),
              ],
            );
    }

    return Column(
      children: [
        // Keeps the list in place while it is refreshed.
        SizedBox(
          height: 4,
          child: loading
              ? LinearProgressIndicator(
                  semanticsLabel: l10n.containersLoadingLabel,
                )
              : null,
        ),
        Expanded(
          child: ListView.separated(
            // Room for the floating action button below the last tile.
            padding: const EdgeInsets.only(bottom: 88),
            itemCount: state.containers.length,
            separatorBuilder: (_, _) => const Divider(height: 1),
            itemBuilder: (context, index) {
              final container = state.containers[index];
              return ContainerTile(
                key: ValueKey(container.id),
                container: container,
                pending: state.pendingIds.contains(container.id),
              );
            },
          ),
        ),
      ],
    );
  }
}

class _CenteredMessage extends StatelessWidget {
  const new({required this.children, super.key});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(mainAxisSize: MainAxisSize.min, children: children),
      ),
    );
  }
}
