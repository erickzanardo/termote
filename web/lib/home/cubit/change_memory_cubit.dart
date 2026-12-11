import 'package:bloc/bloc.dart';
import 'package:containers_repository/containers_repository.dart';
import 'package:equatable/equatable.dart';
import 'package:termote/home/memory/memory_input.dart';

part 'change_memory_state.dart';

/// Backs the form that changes the memory limit of a container.
class ChangeMemoryCubit extends Cubit<ChangeMemoryState> {
  new({required this._containersRepository, required Container container})
    : super(
        ChangeMemoryState(
          container: container,
          memory: container.memory > 0
              ? MemorySize.format(container.memory)
              : '',
        ),
      );

  final ContainersRepository _containersRepository;

  /// Editing the limit clears the error of the previous attempt.
  void memoryChanged(String memory) {
    final edited = state.copyWith(memory: memory);
    emit(
      edited.status == ChangeMemoryStatus.failure
          ? edited.copyWith(
              status: ChangeMemoryStatus.initial,
              error: () => null,
              errorMessage: () => null,
            )
          : edited,
    );
  }

  /// Loads the memory limits. Without them, the field accepts any size from
  /// Docker's minimum.
  Future<void> loadMemoryLimits() async {
    try {
      final limits = await _containersRepository.memoryLimits();
      if (isClosed) return;
      emit(state.copyWith(memoryLimits: limits));
    } on ContainersFailure catch (failure, stackTrace) {
      if (isClosed) return;
      addError(failure, stackTrace);
    }
  }

  Future<void> submit() async {
    if (!state.canSubmit) return;
    emit(
      state.copyWith(
        status: ChangeMemoryStatus.inProgress,
        error: () => null,
        errorMessage: () => null,
      ),
    );
    try {
      final container = await _containersRepository.updateContainerMemory(
        state.container.id,
        MemorySize.parse(state.memory)!,
      );
      if (isClosed) return;
      emit(
        state.copyWith(
          status: ChangeMemoryStatus.success,
          container: container,
        ),
      );
    } on ContainersFailure catch (failure, stackTrace) {
      if (isClosed) return;
      emit(
        state.copyWith(
          status: ChangeMemoryStatus.failure,
          error: () => switch (failure) {
            InvalidContainerFailure() => ChangeMemoryError.invalid,
            ContainerNotFoundFailure() => ChangeMemoryError.notFound,
            ContainersNetworkFailure() => ChangeMemoryError.network,
            ContainersUnauthorizedFailure() => ChangeMemoryError.unauthorized,
            ContainerNameConflictFailure() ||
            ContainerImageFailure() ||
            ContainersUnknownFailure() => ChangeMemoryError.unknown,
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
