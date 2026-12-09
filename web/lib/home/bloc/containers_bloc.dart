import 'package:bloc/bloc.dart';
import 'package:containers_repository/containers_repository.dart';
import 'package:equatable/equatable.dart';

part 'containers_event.dart';
part 'containers_state.dart';

/// Loads the containers and runs the actions on each of them.
///
/// The list is refreshed after every action, whether it succeeded or not, so
/// it always reflects what the server reports.
class ContainersBloc extends Bloc<ContainersEvent, ContainersState> {
  new({required this._containersRepository}) : super(const ContainersState()) {
    on<ContainersRequested>(_onRequested);
    on<ContainerPauseRequested>(
      (event, emit) => _runAction(
        event.id,
        emit,
        () => _containersRepository.pauseContainer(event.id),
      ),
    );
    on<ContainerResumeRequested>(
      (event, emit) => _runAction(
        event.id,
        emit,
        () => _containersRepository.resumeContainer(event.id),
      ),
    );
    on<ContainerDeleteRequested>(
      (event, emit) => _runAction(
        event.id,
        emit,
        () => _containersRepository.deleteContainer(event.id),
      ),
    );
  }

  final ContainersRepository _containersRepository;

  /// Number of the latest fetch, so slower, older fetches are dropped.
  int _latestFetch = 0;

  Future<void> _onRequested(
    ContainersRequested event,
    Emitter<ContainersState> emit,
  ) async {
    emit(state.copyWith(status: ContainersStatus.loading));
    await _fetch(emit);
  }

  Future<void> _runAction(
    String id,
    Emitter<ContainersState> emit,
    Future<void> Function() action,
  ) async {
    if (state.pendingIds.contains(id)) return;
    emit(
      state.copyWith(
        pendingIds: {...state.pendingIds, id},
        actionError: () => null,
      ),
    );
    ContainersError? error;
    try {
      await action();
    } on ContainersFailure catch (failure, stackTrace) {
      error = _toError(failure);
      addError(failure, stackTrace);
    }
    await _fetch(emit);
    emit(
      state.copyWith(
        pendingIds: {...state.pendingIds}..remove(id),
        actionError: () => error,
      ),
    );
  }

  /// Replaces the list with the one the server reports now.
  ///
  /// Fetches run concurrently, so only the latest one started updates the
  /// state: an older one finishing last would show a stale list.
  Future<void> _fetch(Emitter<ContainersState> emit) async {
    final fetch = ++_latestFetch;
    try {
      final containers = await _containersRepository.listContainers();
      if (fetch != _latestFetch) return;
      emit(
        state.copyWith(
          status: ContainersStatus.success,
          containers: containers,
          loadError: () => null,
        ),
      );
    } on ContainersFailure catch (failure, stackTrace) {
      if (fetch != _latestFetch) return;
      emit(
        state.copyWith(
          status: ContainersStatus.failure,
          loadError: () => _toError(failure),
        ),
      );
      addError(failure, stackTrace);
    }
  }

  static ContainersError _toError(ContainersFailure failure) =>
      switch (failure) {
        ContainersNetworkFailure() => ContainersError.network,
        ContainersUnauthorizedFailure() => ContainersError.unauthorized,
        ContainerNotFoundFailure() => ContainersError.notFound,
        ContainerNameConflictFailure() ||
        InvalidContainerFailure() ||
        ContainerImageFailure() ||
        ContainersUnknownFailure() => ContainersError.unknown,
      };
}
