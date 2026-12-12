import 'package:containers_repository/containers_repository.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart' hide Container;
import 'package:termote/home/cubit/clone_container_cubit.dart';
import 'package:termote/l10n/l10n.dart';

/// Shows the [CloneContainerDialog] for [source], with the name prefilled
/// with the default name of a copy, skipping the [takenNames].
///
/// Resolves to the copy, or `null` when the user closed the dialog without
/// cloning.
Future<Container?> showCloneContainerDialog(
  BuildContext context, {
  required Container source,
  Set<String> takenNames = const {},
}) {
  final repository = context.read<ContainersRepository>();
  return showDialog<Container>(
    context: context,
    // Closing while a copy is being made would lose it: the dialog closes
    // itself once done, or through its cancel button.
    barrierDismissible: false,
    builder: (_) => BlocProvider(
      create: (_) => CloneContainerCubit(
        containersRepository: repository,
        source: source,
        takenNames: takenNames,
      ),
      child: const CloneContainerDialog(),
    ),
  );
}

/// Form that clones a container, closing with the copy once made.
class CloneContainerDialog extends StatefulWidget {
  const new({super.key});

  @override
  State<CloneContainerDialog> createState() => _CloneContainerDialogState();
}

class _CloneContainerDialogState extends State<CloneContainerDialog> {
  /// Holds the prefilled name, which the user may edit.
  late final _nameController = TextEditingController(
    text: context.read<CloneContainerCubit>().state.name,
  );

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final cubit = context.read<CloneContainerCubit>();
    final state = context.watch<CloneContainerCubit>().state;
    final inProgress = state.status == CloneContainerStatus.inProgress;
    final showNameError = state.name.isNotEmpty && !state.isNameValid;

    return BlocListener<CloneContainerCubit, CloneContainerState>(
      listenWhen: (previous, current) =>
          current.status == CloneContainerStatus.success &&
          previous.status != current.status,
      listener: (context, state) => Navigator.of(context).pop(state.container),
      child: PopScope(
        canPop: !inProgress,
        child: AlertDialog(
          // Scrolls on short screens, e.g. with the keyboard open.
          scrollable: true,
          title: Text(l10n.cloneContainerDialogTitle(state.source.name)),
          content: ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 280, maxWidth: 400),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(l10n.cloneContainerDialogMessage),
                const SizedBox(height: 16),
                TextField(
                  key: const Key('cloneContainerDialog_name_textField'),
                  controller: _nameController,
                  enabled: !inProgress,
                  autofocus: true,
                  textInputAction: TextInputAction.done,
                  decoration: InputDecoration(
                    labelText: l10n.createContainerNameLabel,
                    errorText: showNameError
                        ? l10n.createContainerNameInvalid
                        : null,
                    errorMaxLines: 3,
                  ),
                  onChanged: cubit.nameChanged,
                  onSubmitted: (_) => cubit.submit(),
                ),
                if (inProgress)
                  Padding(
                    padding: const EdgeInsets.only(top: 16),
                    // The server reports no progress: say why it takes long.
                    child: Semantics(
                      liveRegion: true,
                      child: Text(
                        l10n.cloneContainerInProgressHint,
                        key: const Key('cloneContainerDialog_inProgress_text'),
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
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
                          CloneContainerError.conflict =>
                            l10n.createContainerConflictError,
                          CloneContainerError.invalid =>
                            state.errorMessage ??
                                l10n.cloneContainerInvalidError,
                          CloneContainerError.notFound =>
                            l10n.containersNotFoundError,
                          CloneContainerError.network =>
                            l10n.containersNetworkError,
                          CloneContainerError.unauthorized =>
                            l10n.containersUnauthorizedError,
                          CloneContainerError.unknown =>
                            l10n.containersUnknownError,
                        },
                        key: const Key('cloneContainerDialog_error_text'),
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
              key: const Key('cloneContainerDialog_cancel_button'),
              onPressed: inProgress ? null : () => Navigator.of(context).pop(),
              child: Text(l10n.dialogCancelButton),
            ),
            FilledButton(
              key: const Key('cloneContainerDialog_submit_button'),
              onPressed: state.canSubmit ? cubit.submit : null,
              child: inProgress
                  ? SizedBox.square(
                      dimension: 20,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        semanticsLabel: l10n.cloneContainerInProgressLabel,
                      ),
                    )
                  : Text(l10n.cloneContainerSubmitButton),
            ),
          ],
        ),
      ),
    );
  }
}
