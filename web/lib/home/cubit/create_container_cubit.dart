import 'package:bloc/bloc.dart';
import 'package:containers_repository/containers_repository.dart';
import 'package:equatable/equatable.dart';

part 'create_container_state.dart';

/// Backs the create container form.
class CreateContainerCubit extends Cubit<CreateContainerState> {
  new({required this._containersRepository})
    : super(const CreateContainerState());

  final ContainersRepository _containersRepository;

  void nameChanged(String name) => emit(_edited(state.copyWith(name: name)));

  void imageChanged(String image) =>
      emit(_edited(state.copyWith(image: image)));

  /// Editing a field clears the error of the previous attempt.
  CreateContainerState _edited(CreateContainerState state) =>
      state.status == CreateContainerStatus.failure
      ? state.copyWith(
          status: CreateContainerStatus.initial,
          error: () => null,
          errorMessage: () => null,
        )
      : state;

  Future<void> submit() async {
    if (!state.canSubmit) return;
    emit(
      state.copyWith(
        status: CreateContainerStatus.inProgress,
        error: () => null,
        errorMessage: () => null,
      ),
    );
    final image = state.image.trim();
    try {
      final container = await _containersRepository.createContainer(
        name: state.name.trim(),
        image: image.isEmpty ? null : image,
      );
      if (isClosed) return;
      emit(
        state.copyWith(
          status: CreateContainerStatus.success,
          container: container,
        ),
      );
    } on ContainersFailure catch (failure, stackTrace) {
      if (isClosed) return;
      emit(
        state.copyWith(
          status: CreateContainerStatus.failure,
          error: () => switch (failure) {
            ContainerNameConflictFailure() => CreateContainerError.conflict,
            InvalidContainerFailure() => CreateContainerError.invalid,
            ContainerImageFailure(notFound: true) =>
              CreateContainerError.imageNotFound,
            ContainerImageFailure(notFound: false) =>
              CreateContainerError.imagePull,
            ContainersNetworkFailure() => CreateContainerError.network,
            ContainersUnauthorizedFailure() =>
              CreateContainerError.unauthorized,
            ContainerNotFoundFailure() ||
            ContainersUnknownFailure() => CreateContainerError.unknown,
          },
          errorMessage: () => switch (failure) {
            InvalidContainerFailure(:final message) ||
            ContainerImageFailure(:final message) => message,
            _ => null,
          },
        ),
      );
      addError(failure, stackTrace);
    }
  }
}
