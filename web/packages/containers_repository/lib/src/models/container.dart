import 'package:meta/meta.dart';

/// The lifecycle status of a [Container].
enum ContainerStatus {
  /// The container is running and a terminal can be opened.
  running,

  /// The container is paused (stopped); its filesystem is kept.
  stopped,

  /// Any other status reported by Docker, e.g. `restarting` or `dead`.
  ///
  /// Docker's `exited` and `created` states map to [stopped].
  unknown;

  /// Maps the raw status reported by the API to a [ContainerStatus].
  static ContainerStatus fromApi(String status) => switch (status) {
    'running' => running,
    'stopped' || 'exited' || 'created' => stopped,
    _ => unknown,
  };
}

/// {@template container}
/// A container managed by Termote.
/// {@endtemplate}
@immutable
class Container {
  /// {@macro container}
  const new({
    required this.id,
    required this.name,
    required this.image,
    required this.status,
    required this.createdAt,
    this.memory = 0,
  });

  /// The Docker container id.
  final String id;

  /// The container name.
  final String name;

  /// The image the container was created from.
  final String image;

  /// The lifecycle status of the container.
  final ContainerStatus status;

  /// When the container was created.
  final DateTime createdAt;

  /// The memory limit in bytes; `0` means unlimited.
  final int memory;

  /// Returns a copy of this container with the given fields replaced.
  Container copyWith({ContainerStatus? status}) => Container(
    id: id,
    name: name,
    image: image,
    status: status ?? this.status,
    createdAt: createdAt,
    memory: memory,
  );

  @override
  bool operator ==(Object other) =>
      other is Container &&
      other.id == id &&
      other.name == name &&
      other.image == image &&
      other.status == status &&
      other.createdAt == createdAt &&
      other.memory == memory;

  @override
  int get hashCode => Object.hash(id, name, image, status, createdAt, memory);

  @override
  String toString() =>
      'Container(id: $id, name: $name, image: $image, '
      'status: $status, createdAt: $createdAt, memory: $memory)';
}
