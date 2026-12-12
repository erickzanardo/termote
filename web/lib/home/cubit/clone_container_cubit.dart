import 'package:bloc/bloc.dart';
import 'package:containers_repository/containers_repository.dart';
import 'package:equatable/equatable.dart';
import 'package:termote/home/container_name/container_name.dart';

part 'clone_container_state.dart';

/// Backs the form that clones a container.
class CloneContainerCubit extends Cubit<CloneContainerState> {
  /// The name is prefilled with the default name of a copy of [source],
  /// skipping the [takenNames].
  new({
    required this._containersRepository,
    required Container source,
    Set<String> takenNames = const {},
  }) : super(
         CloneContainerState(
           source: source,
           name: defaultCloneName(source.name, takenNames),
         ),
       );

  final ContainersRepository _containersRepository;

  /// Editing the name clears the error of the previous attempt.
  void nameChanged(String name) {
    final edited = state.copyWith(name: name);
    emit(
      edited.status == CloneContainerStatus.failure
          ? edited.copyWith(
              status: CloneContainerStatus.initial,
              error: () => null,
              errorMessage: () => null,
            )
          : edited,
    );
  }

  Future<void> submit() async {
    if (!state.canSubmit) return;
    emit(
      state.copyWith(
        status: CloneContainerStatus.inProgress,
        error: () => null,
        errorMessage: () => null,
      ),
    );
    try {
      final container = await _containersRepository.cloneContainer(
        state.source.id,
        name: state.name.trim(),
      );
      if (isClosed) return;
      emit(
        state.copyWith(
          status: CloneContainerStatus.success,
          container: container,
        ),
      );
    } on ContainersFailure catch (failure, stackTrace) {
      if (isClosed) return;
      emit(
        state.copyWith(
          status: CloneContainerStatus.failure,
          error: () => switch (failure) {
            ContainerNameConflictFailure() => CloneContainerError.conflict,
            InvalidContainerFailure() => CloneContainerError.invalid,
            ContainerNotFoundFailure() => CloneContainerError.notFound,
            ContainersNetworkFailure() => CloneContainerError.network,
            ContainersUnauthorizedFailure() => CloneContainerError.unauthorized,
            ContainerImageFailure() ||
            ContainersUnknownFailure() => CloneContainerError.unknown,
          },
          errorMessage: () => switch (failure) {
            InvalidContainerFailure(:final message) => message,
            _ => null,
          },
        ),
      );
      addError(failure, stackTrace);
    }
  }
}
