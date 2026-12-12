import 'dart:async';

import 'package:containers_repository/containers_repository.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart' hide Container;
import 'package:termote/home/cubit/change_memory_cubit.dart';
import 'package:termote/home/memory/memory_field.dart';
import 'package:termote/l10n/l10n.dart';

/// Shows the [ChangeMemoryDialog] for [container].
///
/// Resolves to the updated container, or `null` when the user closed the
/// dialog without changing the limit.
Future<Container?> showChangeMemoryDialog(
  BuildContext context, {
  required Container container,
}) {
  final repository = context.read<ContainersRepository>();
  return showDialog<Container>(
    context: context,
    // The dialog closes itself once done, or through its cancel button, so a
    // request still running is not mistaken for a canceled one.
    barrierDismissible: false,
    builder: (_) => BlocProvider(
      create: (_) {
        final cubit = ChangeMemoryCubit(
          containersRepository: repository,
          container: container,
        );
        unawaited(cubit.loadMemoryLimits());
        return cubit;
      },
      child: const ChangeMemoryDialog(),
    ),
  );
}

/// Form that changes the memory limit of a container, closing with the
/// updated container once saved.
class ChangeMemoryDialog extends StatelessWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final cubit = context.read<ChangeMemoryCubit>();
    final state = context.watch<ChangeMemoryCubit>().state;
    final inProgress = state.status == ChangeMemoryStatus.inProgress;

    return BlocListener<ChangeMemoryCubit, ChangeMemoryState>(
      listenWhen: (previous, current) =>
          current.status == ChangeMemoryStatus.success &&
          previous.status != current.status,
      listener: (context, state) => Navigator.of(context).pop(state.container),
      child: PopScope(
        canPop: !inProgress,
        child: AlertDialog(
          // Scrolls on short screens, e.g. with the keyboard open.
          scrollable: true,
          title: Text(l10n.changeMemoryDialogTitle(state.container.name)),
          content: ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 280, maxWidth: 400),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(l10n.changeMemoryDialogMessage),
                const SizedBox(height: 16),
                MemoryField(
                  value: state.memory,
                  limits: state.memoryLimits,
                  error: state.memoryError,
                  enabled: !inProgress,
                  autofocus: true,
                  helperText: l10n.memoryFieldHelper,
                  onChanged: cubit.memoryChanged,
                  onSubmitted: (_) => cubit.submit(),
                ),
                if (state.isLowering && state.memoryError == null)
                  Padding(
                    padding: const EdgeInsets.only(top: 16),
                    child: Text(
                      l10n.changeMemoryLowerWarning,
                      key: const Key('changeMemoryDialog_lowerWarning_text'),
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ),
                if (state.error case final error?)
                  Padding(
                    padding: const EdgeInsets.only(top: 16),
                    // A live region, so screen readers announce the error.
                    child: Semantics(
                      liveRegion: true,
                      child: Text(
                        switch (error) {
                          ChangeMemoryError.invalid =>
                            state.errorMessage ?? l10n.changeMemoryInvalidError,
                          ChangeMemoryError.notFound =>
                            l10n.containersNotFoundError,
                          ChangeMemoryError.network =>
                            l10n.containersNetworkError,
                          ChangeMemoryError.unauthorized =>
                            l10n.containersUnauthorizedError,
                          ChangeMemoryError.unknown =>
                            l10n.containersUnknownError,
                        },
                        key: const Key('changeMemoryDialog_error_text'),
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
              key: const Key('changeMemoryDialog_cancel_button'),
              onPressed: inProgress ? null : () => Navigator.of(context).pop(),
              child: Text(l10n.dialogCancelButton),
            ),
            FilledButton(
              key: const Key('changeMemoryDialog_submit_button'),
              onPressed: state.canSubmit ? cubit.submit : null,
              child: inProgress
                  ? SizedBox.square(
                      dimension: 20,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        semanticsLabel: l10n.changeMemoryInProgressLabel,
                      ),
                    )
                  : Text(l10n.changeMemorySubmitButton),
            ),
          ],
        ),
      ),
    );
  }
}
