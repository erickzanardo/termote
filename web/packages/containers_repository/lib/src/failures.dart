/// {@template containers_failure}
/// Base class for every error thrown by the containers repository.
/// {@endtemplate}
sealed class ContainersFailure implements Exception {
  /// {@macro containers_failure}
  const new(this.error);

  /// The underlying error.
  final Object error;

  @override
  String toString() {
    final name = switch (this) {
      ContainerNameConflictFailure() => 'ContainerNameConflictFailure',
      InvalidContainerFailure() => 'InvalidContainerFailure',
      ContainerImageFailure() => 'ContainerImageFailure',
      ContainerNotFoundFailure() => 'ContainerNotFoundFailure',
      ContainersUnauthorizedFailure() => 'ContainersUnauthorizedFailure',
      ContainersNetworkFailure() => 'ContainersNetworkFailure',
      ContainersUnknownFailure() => 'ContainersUnknownFailure',
    };
    return '$name($error)';
  }
}

/// {@template container_name_conflict_failure}
/// Thrown when creating or cloning a container with a name already in use.
/// {@endtemplate}
final class ContainerNameConflictFailure extends ContainersFailure {
  /// {@macro container_name_conflict_failure}
  const new(super.error);
}

/// {@template invalid_container_failure}
/// Thrown when the API rejects the request, e.g. an invalid container name.
/// {@endtemplate}
final class InvalidContainerFailure extends ContainersFailure {
  /// {@macro invalid_container_failure}
  const new(super.error, {this.message});

  /// The reason given by the API, when present.
  final String? message;
}

/// {@template container_image_failure}
/// Thrown when creating a container whose image cannot be pulled.
/// {@endtemplate}
final class ContainerImageFailure extends ContainersFailure {
  /// {@macro container_image_failure}
  const new(super.error, {required this.notFound, this.message});

  /// Whether the image does not exist or needs registry credentials, as
  /// opposed to a registry or network error.
  final bool notFound;

  /// The reason given by the API, naming the image, when present.
  final String? message;
}

/// {@template container_not_found_failure}
/// Thrown when the target container does not exist or is not managed by
/// Termote.
/// {@endtemplate}
final class ContainerNotFoundFailure extends ContainersFailure {
  /// {@macro container_not_found_failure}
  const new(super.error);
}

/// {@template containers_unauthorized_failure}
/// Thrown when there is no valid session.
/// {@endtemplate}
final class ContainersUnauthorizedFailure extends ContainersFailure {
  /// {@macro containers_unauthorized_failure}
  const new(super.error);
}

/// {@template containers_network_failure}
/// Thrown when the API could not be reached.
/// {@endtemplate}
final class ContainersNetworkFailure extends ContainersFailure {
  /// {@macro containers_network_failure}
  const new(super.error);
}

/// {@template containers_unknown_failure}
/// Thrown for any other error.
/// {@endtemplate}
final class ContainersUnknownFailure extends ContainersFailure {
  /// {@macro containers_unknown_failure}
  const new(super.error);
}
