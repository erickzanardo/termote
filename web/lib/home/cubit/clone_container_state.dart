part of 'clone_container_cubit.dart';

enum CloneContainerStatus { initial, inProgress, success, failure }

/// Why cloning the container failed.
enum CloneContainerError {
  conflict,
  invalid,
  notFound,
  network,
  unauthorized,
  unknown,
}

final class CloneContainerState extends Equatable {
  const new({
    required this.source,
    required this.name,
    this.status = CloneContainerStatus.initial,
    this.error,
    this.errorMessage,
    this.container,
  });

  /// The container to copy.
  final Container source;

  /// The name of the copy as typed.
  final String name;

  final CloneContainerStatus status;

  /// Set when [status] is [CloneContainerStatus.failure].
  final CloneContainerError? error;

  /// The reason the server gave for rejecting the request, when it gave one.
  final String? errorMessage;

  /// The copy, once [status] is [CloneContainerStatus.success].
  final Container? container;

  /// Whether [name] is a valid container name.
  bool get isNameValid => isValidContainerName(name.trim());

  /// Whether the form can be submitted now. It cannot while a copy is being
  /// made, so the container is not copied twice.
  bool get canSubmit =>
      isNameValid &&
      status != CloneContainerStatus.inProgress &&
      status != CloneContainerStatus.success;

  CloneContainerState copyWith({
    String? name,
    CloneContainerStatus? status,
    CloneContainerError? Function()? error,
    String? Function()? errorMessage,
    Container? container,
  }) {
    return CloneContainerState(
      source: source,
      name: name ?? this.name,
      status: status ?? this.status,
      error: error != null ? error() : this.error,
      errorMessage: errorMessage != null ? errorMessage() : this.errorMessage,
      container: container ?? this.container,
    );
  }

  @override
  List<Object?> get props => [
    source,
    name,
    status,
    error,
    errorMessage,
    container,
  ];
}
