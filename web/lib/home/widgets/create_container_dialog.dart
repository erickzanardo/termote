import 'dart:async';

import 'package:containers_repository/containers_repository.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart' hide Container;
import 'package:termote/home/cubit/create_container_cubit.dart';
import 'package:termote/home/memory/memory_field.dart';
import 'package:termote/l10n/l10n.dart';

/// Shows the [CreateContainerDialog].
///
/// Resolves to the created container, or `null` when the user closed the
/// dialog without creating one.
Future<Container?> showCreateContainerDialog(BuildContext context) {
  final repository = context.read<ContainersRepository>();
  return showDialog<Container>(
    context: context,
    // Closing while a request runs would lose the created container: the
    // dialog closes itself once done, or through its cancel button.
    barrierDismissible: false,
    builder: (_) => BlocProvider(
      create: (_) {
        final cubit = CreateContainerCubit(containersRepository: repository);
        unawaited(cubit.loadMemoryLimits());
        return cubit;
      },
      child: const CreateContainerDialog(),
    ),
  );
}

/// Form that creates a container, closing with it once created.
class CreateContainerDialog extends StatelessWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final cubit = context.read<CreateContainerCubit>();
    final inProgress = context.select<CreateContainerCubit, bool>(
      (cubit) => cubit.state.status == CreateContainerStatus.inProgress,
    );
    final showNameError = context.select<CreateContainerCubit, bool>(
      (cubit) => cubit.state.name.isNotEmpty && !cubit.state.isNameValid,
    );

    return BlocListener<CreateContainerCubit, CreateContainerState>(
      listenWhen: (previous, current) =>
          current.status == CreateContainerStatus.success &&
          previous.status != current.status,
      listener: (context, state) => Navigator.of(context).pop(state.container),
      child: PopScope(
        canPop: !inProgress,
        child: AlertDialog(
          // Scrolls on short screens, e.g. with the keyboard open.
          scrollable: true,
          title: Text(l10n.createContainerDialogTitle),
          content: ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 280, maxWidth: 400),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                  key: const Key('createContainerDialog_name_textField'),
                  enabled: !inProgress,
                  autofocus: true,
                  textInputAction: TextInputAction.next,
                  decoration: InputDecoration(
                    labelText: l10n.createContainerNameLabel,
                    errorText: showNameError
                        ? l10n.createContainerNameInvalid
                        : null,
                    errorMaxLines: 3,
                  ),
                  onChanged: cubit.nameChanged,
                ),
                const SizedBox(height: 16),
                TextField(
                  key: const Key('createContainerDialog_image_textField'),
                  enabled: !inProgress,
                  textInputAction: TextInputAction.done,
                  decoration: InputDecoration(
                    labelText: l10n.createContainerImageLabel,
                    helperText: l10n.createContainerImageHelper,
                    helperMaxLines: 2,
                  ),
                  onChanged: cubit.imageChanged,
                  onSubmitted: (_) => cubit.submit(),
                ),
                const SizedBox(height: 16),
                const _MemoryField(),
                if (inProgress) const _InProgressHint(),
                const _CreateContainerErrorText(),
              ],
            ),
          ),
          actions: [
            TextButton(
              key: const Key('createContainerDialog_cancel_button'),
              onPressed: inProgress ? null : () => Navigator.of(context).pop(),
              child: Text(l10n.dialogCancelButton),
            ),
            const _SubmitButton(),
          ],
        ),
      ),
    );
  }
}

class _MemoryField extends StatelessWidget {
  const new();

  @override
  Widget build(BuildContext context) {
    final cubit = context.read<CreateContainerCubit>();
    final state = context.watch<CreateContainerCubit>().state;
    return MemoryField(
      value: state.memory,
      limits: state.memoryLimits,
      error: state.memoryError,
      enabled: state.status != CreateContainerStatus.inProgress,
      helperText: context.l10n.createContainerMemoryHelper,
      onChanged: cubit.memoryChanged,
      onSubmitted: (_) => cubit.submit(),
    );
  }
}

class _CreateContainerErrorText extends StatelessWidget {
  const new();

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final (error, message) = context
        .select<CreateContainerCubit, (CreateContainerError?, String?)>(
          (cubit) => (cubit.state.error, cubit.state.errorMessage),
        );
    if (error == null) return const SizedBox.shrink();

    return Padding(
      padding: const EdgeInsets.only(top: 16),
      // A live region, so screen readers announce the error when it appears.
      child: Semantics(
        liveRegion: true,
        child: Text(
          switch (error) {
            CreateContainerError.conflict => l10n.createContainerConflictError,
            CreateContainerError.invalid =>
              message ?? l10n.createContainerInvalidError,
            CreateContainerError.imageNotFound =>
              message ?? l10n.createContainerImageNotFoundError,
            CreateContainerError.imagePull =>
              message ?? l10n.createContainerImagePullError,
            CreateContainerError.network => l10n.containersNetworkError,
            CreateContainerError.unauthorized =>
              l10n.containersUnauthorizedError,
            CreateContainerError.unknown => l10n.containersUnknownError,
          },
          key: const Key('createContainerDialog_error_text'),
          style: TextStyle(color: Theme.of(context).colorScheme.error),
        ),
      ),
    );
  }
}

/// Explains why creating a container can take long: the server may be
/// pulling its image, and reports no progress.
class _InProgressHint extends StatelessWidget {
  const new();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 16),
      child: Semantics(
        liveRegion: true,
        child: Text(
          context.l10n.createContainerInProgressHint,
          key: const Key('createContainerDialog_inProgress_text'),
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ),
    );
  }
}

class _SubmitButton extends StatelessWidget {
  const new();

  @override
  Widget build(BuildContext context) {
    final canSubmit = context.select<CreateContainerCubit, bool>(
      (cubit) => cubit.state.canSubmit,
    );
    final inProgress = context.select<CreateContainerCubit, bool>(
      (cubit) => cubit.state.status == CreateContainerStatus.inProgress,
    );

    return FilledButton(
      key: const Key('createContainerDialog_submit_button'),
      onPressed: canSubmit
          ? () => context.read<CreateContainerCubit>().submit()
          : null,
      child: inProgress
          ? SizedBox.square(
              dimension: 20,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                semanticsLabel: context.l10n.createContainerInProgressLabel,
              ),
            )
          : Text(context.l10n.createContainerSubmitButton),
    );
  }
}
