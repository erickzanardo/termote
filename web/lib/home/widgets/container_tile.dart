import 'package:containers_repository/containers_repository.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart' hide Container;
import 'package:termote/home/bloc/containers_bloc.dart';
import 'package:termote/home/widgets/change_memory_dialog.dart';
import 'package:termote/home/widgets/clone_container_dialog.dart';
import 'package:termote/l10n/l10n.dart';
import 'package:termote/terminal/terminal.dart';

/// A container with its status and the actions it supports.
class ContainerTile extends StatelessWidget {
  const new({required this.container, required this.pending, super.key});

  final Container container;

  /// Whether an action is running on the [container].
  final bool pending;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final bloc = context.read<ContainersBloc>();
    final running = container.status == ContainerStatus.running;
    final createdAt = DateFormat.yMMMd(
      Localizations.localeOf(context).toLanguageTag(),
    ).format(container.createdAt.toLocal());

    return ListTile(
      title: Text(container.name),
      subtitle: Wrap(
        spacing: 8,
        runSpacing: 4,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          ContainerStatusChip(status: container.status),
          Text(container.image),
          Text(l10n.containerCreatedAt(createdAt)),
          Text(
            container.memory > 0
                ? l10n.containerMemory(MemorySize.format(container.memory))
                : l10n.containerMemoryUnlimited,
          ),
        ],
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (pending)
            Padding(
              padding: const EdgeInsets.all(12),
              child: SizedBox.square(
                dimension: 24,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  semanticsLabel: l10n.containerActionInProgressLabel(
                    container.name,
                  ),
                ),
              ),
            )
          else if (running)
            IconButton(
              key: const Key('containerTile_pause_iconButton'),
              tooltip: l10n.containerPauseTooltip,
              icon: const Icon(Icons.pause),
              onPressed: () => bloc.add(ContainerPauseRequested(container.id)),
            )
          else
            IconButton(
              key: const Key('containerTile_resume_iconButton'),
              tooltip: l10n.containerResumeTooltip,
              icon: const Icon(Icons.play_arrow),
              onPressed: () => bloc.add(ContainerResumeRequested(container.id)),
            ),
          IconButton(
            key: const Key('containerTile_memory_iconButton'),
            tooltip: l10n.containerChangeMemoryTooltip,
            icon: const Icon(Icons.memory),
            onPressed: pending
                ? null
                : () async {
                    final updated = await showChangeMemoryDialog(
                      context,
                      container: container,
                    );
                    if (updated != null) {
                      bloc.add(const ContainersRequested());
                    }
                  },
          ),
          IconButton(
            key: const Key('containerTile_clone_iconButton'),
            tooltip: l10n.containerCloneTooltip,
            icon: const Icon(Icons.copy_all_outlined),
            onPressed: pending
                ? null
                : () async {
                    final copy = await showCloneContainerDialog(
                      context,
                      source: container,
                      takenNames: {
                        for (final other in bloc.state.containers) other.name,
                      },
                    );
                    if (copy != null) {
                      bloc.add(const ContainersRequested());
                    }
                  },
          ),
          IconButton(
            key: const Key('containerTile_delete_iconButton'),
            tooltip: l10n.containerDeleteTooltip,
            icon: const Icon(Icons.delete_outline),
            onPressed: pending
                ? null
                : () async {
                    final confirmed = await showDeleteContainerDialog(
                      context,
                      name: container.name,
                    );
                    if (confirmed) {
                      bloc.add(ContainerDeleteRequested(container.id));
                    }
                  },
          ),
          IconButton(
            key: const Key('containerTile_open_iconButton'),
            tooltip: l10n.containerOpenTooltip,
            icon: const Icon(Icons.terminal),
            onPressed: running && !pending
                ? () => context.go(
                    TerminalPage.location(container.id, name: container.name),
                  )
                : null,
          ),
        ],
      ),
    );
  }
}

/// Shows the [status] of a container.
class ContainerStatusChip extends StatelessWidget {
  const new({required this.status, super.key});

  final ContainerStatus status;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = Theme.of(context).colorScheme;
    final (label, background, foreground) = switch (status) {
      ContainerStatus.running => (
        l10n.containerStatusRunning,
        colors.primaryContainer,
        colors.onPrimaryContainer,
      ),
      ContainerStatus.stopped => (
        l10n.containerStatusStopped,
        colors.surfaceContainerHighest,
        colors.onSurfaceVariant,
      ),
      ContainerStatus.unknown => (
        l10n.containerStatusUnknown,
        colors.errorContainer,
        colors.onErrorContainer,
      ),
    };
    // Read as plain text: the chip's own semantics announce a checkbox.
    return Semantics(
      label: label,
      excludeSemantics: true,
      child: Chip(
        label: Text(label),
        labelStyle: TextStyle(color: foreground),
        backgroundColor: background,
        side: BorderSide.none,
        visualDensity: VisualDensity.compact,
        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
    );
  }
}

/// Asks the user to confirm deleting the container called [name].
///
/// Resolves to whether they confirmed.
Future<bool> showDeleteContainerDialog(
  BuildContext context, {
  required String name,
}) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (context) {
      final l10n = context.l10n;
      return AlertDialog(
        title: Text(l10n.deleteContainerDialogTitle(name)),
        content: Text(l10n.deleteContainerDialogMessage),
        actions: [
          TextButton(
            key: const Key('deleteContainerDialog_cancel_button'),
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(l10n.dialogCancelButton),
          ),
          FilledButton(
            key: const Key('deleteContainerDialog_confirm_button'),
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.error,
              foregroundColor: Theme.of(context).colorScheme.onError,
            ),
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(l10n.deleteContainerDialogConfirm),
          ),
        ],
      );
    },
  );
  return confirmed ?? false;
}
