import 'package:meta/meta.dart';

/// {@template container_dto}
/// A Termote managed container, as returned by the containers endpoints.
///
/// [status] is the raw status reported by the API (`running`, `stopped` or
/// any other Docker state).
/// {@endtemplate}
@immutable
class ContainerDto {
  /// {@macro container_dto}
  const new({
    required this.id,
    required this.name,
    required this.image,
    required this.status,
    required this.createdAt,
  });

  /// Builds a [ContainerDto] from its JSON representation.
  ///
  /// Throws a [FormatException] when [json] does not have the expected shape.
  factory fromJson(Map<String, dynamic> json) {
    return ContainerDto(
      id: _string(json, 'id'),
      name: _string(json, 'name'),
      image: _string(json, 'image'),
      status: _string(json, 'status'),
      createdAt: _utcDate(json, 'createdAt'),
    );
  }

  factory _fromItem(Object? item) {
    if (item is! Map<String, dynamic>) {
      throw const FormatException('Expected a container object');
    }
    return ContainerDto.fromJson(item);
  }

  /// Parses the `GET /api/containers` response body:
  /// `{"containers": [...]}`.
  ///
  /// Throws a [FormatException] when [json] does not have the expected shape.
  static List<ContainerDto> listFromJson(Map<String, dynamic> json) {
    final containers = json['containers'];
    if (containers is! List<dynamic>) {
      throw const FormatException('Expected "containers" to be a list');
    }
    return [
      for (final container in containers) ContainerDto._fromItem(container),
    ];
  }

  static DateTime _utcDate(Map<String, dynamic> json, String key) {
    final date = DateTime.parse(_string(json, key));
    if (!date.isUtc) {
      throw FormatException('Expected "$key" to have a timezone');
    }
    return date;
  }

  static String _string(Map<String, dynamic> json, String key) {
    final value = json[key];
    if (value is! String) {
      throw FormatException('Expected "$key" to be a string');
    }
    return value;
  }

  /// The Docker container id.
  final String id;

  /// The container name.
  final String name;

  /// The image the container was created from.
  final String image;

  /// The raw container status, e.g. `running` or `stopped`.
  final String status;

  /// When the container was created.
  final DateTime createdAt;

  /// The JSON representation of this container.
  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'image': image,
    'status': status,
    'createdAt': createdAt.toUtc().toIso8601String(),
  };

  @override
  bool operator ==(Object other) =>
      other is ContainerDto &&
      other.id == id &&
      other.name == name &&
      other.image == image &&
      other.status == status &&
      other.createdAt == createdAt;

  @override
  int get hashCode => Object.hash(id, name, image, status, createdAt);

  @override
  String toString() =>
      'ContainerDto(id: $id, name: $name, image: $image, '
      'status: $status, createdAt: $createdAt)';
}
