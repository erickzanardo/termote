import 'package:containers_repository/containers_repository.dart';
import 'package:termote_api_client/termote_api_client.dart';

/// {@template containers_repository}
/// Lists, creates, clones, pauses, resumes and deletes the containers
/// managed by Termote.
///
/// Every method throws a [ContainersFailure] when it fails.
/// {@endtemplate}
class ContainersRepository {
  /// {@macro containers_repository}
  new({required this._apiClient});

  final TermoteApiClient _apiClient;

  /// Lists the containers managed by Termote.
  Future<List<Container>> listContainers() => _guard(() async {
    final containers = await _apiClient.listContainers();
    return containers.map(_toContainer).toList();
  });

  /// Returns the memory limits a container may be given.
  Future<MemoryLimits> memoryLimits() => _guard(() async {
    final limits = await _apiClient.memoryLimits();
    return MemoryLimits(
      defaultMemory: limits.defaultMemory,
      min: limits.min,
      max: limits.max,
    );
  });

  /// Creates and starts a container called [name].
  ///
  /// When [image] is omitted or blank the server uses its default image, and
  /// when [memory] (a limit in bytes) is omitted its default memory limit.
  /// Throws [ContainerNameConflictFailure] when [name] is already in use and
  /// [ContainerImageFailure] when the image cannot be pulled.
  Future<Container> createContainer({
    required String name,
    String? image,
    int? memory,
  }) => _guard(creating: true, () async {
    final container = await _apiClient.createContainer(
      name: name,
      image: image,
      memory: memory,
    );
    return _toContainer(container);
  });

  /// Sets the memory limit of the container with [id] to [memory] bytes,
  /// keeping its files and processes, and returns the updated container.
  ///
  /// Throws [InvalidContainerFailure] when the limit is out of range.
  Future<Container> updateContainerMemory(String id, int memory) =>
      _guard(() async {
        final container = await _apiClient.updateContainerMemory(id, memory);
        return _toContainer(container);
      });

  /// Creates and starts a copy of the container with [id], with a copy of its
  /// files and the same resource limits, and returns the copy.
  ///
  /// When [name] is omitted or blank the server names it `<source>-copy`.
  /// Copying a big container can take minutes. Throws
  /// [ContainerNameConflictFailure] when [name] is already in use.
  Future<Container> cloneContainer(String id, {String? name}) =>
      _guard(creating: true, () async {
        final container = await _apiClient.cloneContainer(id, name: name);
        return _toContainer(container);
      });

  /// Pauses (stops) the container with [id], keeping its filesystem.
  Future<void> pauseContainer(String id) =>
      _guard(() => _apiClient.pauseContainer(id));

  /// Resumes (starts) the container with [id].
  Future<void> resumeContainer(String id) =>
      _guard(() => _apiClient.resumeContainer(id));

  /// Deletes the container with [id].
  Future<void> deleteContainer(String id) =>
      _guard(() => _apiClient.deleteContainer(id));

  static Container _toContainer(ContainerDto dto) => Container(
    id: dto.id,
    name: dto.name,
    image: dto.image,
    status: ContainerStatus.fromApi(dto.status),
    createdAt: dto.createdAt,
    memory: dto.memory,
  );

  /// Runs [action], turning API errors into [ContainersFailure]s.
  ///
  /// A `409` is a name conflict only when [creating] a container, from
  /// scratch or as a copy.
  static Future<T> _guard<T>(
    Future<T> Function() action, {
    bool creating = false,
  }) async {
    try {
      return await action();
    } on TermoteApiException catch (error, stackTrace) {
      Error.throwWithStackTrace(
        _toFailure(error, creating: creating),
        stackTrace,
      );
    }
  }

  static ContainersFailure _toFailure(
    TermoteApiException error, {
    required bool creating,
  }) => switch (error) {
    UnauthorizedException() => ContainersUnauthorizedFailure(error),
    NetworkException() => ContainersNetworkFailure(error),
    ServerException(statusCode: 409) when creating =>
      ContainerNameConflictFailure(error),
    ServerException(code: ApiErrorCodes.imageNotFound, :final message) =>
      ContainerImageFailure(error, notFound: true, message: message),
    ServerException(code: ApiErrorCodes.imagePullFailed, :final message) =>
      ContainerImageFailure(error, notFound: false, message: message),
    ServerException(statusCode: 404) => ContainerNotFoundFailure(error),
    ServerException(statusCode: 400, :final message) => InvalidContainerFailure(
      error,
      message: message,
    ),
    _ => ContainersUnknownFailure(error),
  };
}
