part of 'containers_bloc.dart';

sealed class ContainersEvent extends Equatable {
  const new();

  @override
  List<Object?> get props => [];
}

/// Loads the containers, or refreshes the ones already loaded.
final class ContainersRequested extends ContainersEvent {
  const new();
}

/// Pauses the container with [id].
final class ContainerPauseRequested extends ContainersEvent {
  const new(this.id);

  final String id;

  @override
  List<Object?> get props => [id];
}

/// Resumes the container with [id].
final class ContainerResumeRequested extends ContainersEvent {
  const new(this.id);

  final String id;

  @override
  List<Object?> get props => [id];
}

/// Deletes the container with [id].
final class ContainerDeleteRequested extends ContainersEvent {
  const new(this.id);

  final String id;

  @override
  List<Object?> get props => [id];
}
