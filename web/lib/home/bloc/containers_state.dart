part of 'containers_bloc.dart';

enum ContainersStatus { initial, loading, success, failure }

/// Why loading the containers, or an action on one of them, failed.
enum ContainersError { network, unauthorized, notFound, unknown }

final class ContainersState extends Equatable {
  const new({
    this.status = ContainersStatus.initial,
    this.containers = const [],
    this.loadError,
    this.pendingIds = const {},
    this.actionError,
  });

  final ContainersStatus status;

  /// The containers of the last successful load.
  final List<Container> containers;

  /// Set when [status] is [ContainersStatus.failure].
  final ContainersError? loadError;

  /// Ids of the containers with an action running.
  final Set<String> pendingIds;

  /// Why the last finished action failed, or `null` when it succeeded.
  final ContainersError? actionError;

  ContainersState copyWith({
    ContainersStatus? status,
    List<Container>? containers,
    ContainersError? Function()? loadError,
    Set<String>? pendingIds,
    ContainersError? Function()? actionError,
  }) {
    return ContainersState(
      status: status ?? this.status,
      containers: containers ?? this.containers,
      loadError: loadError != null ? loadError() : this.loadError,
      pendingIds: pendingIds ?? this.pendingIds,
      actionError: actionError != null ? actionError() : this.actionError,
    );
  }

  @override
  List<Object?> get props => [
    status,
    containers,
    loadError,
    pendingIds,
    actionError,
  ];
}
