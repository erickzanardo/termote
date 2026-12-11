import 'package:meta/meta.dart';

/// {@template memory_limits_dto}
/// The memory limits a container may be given, in bytes, as returned by
/// `GET /api/limits`.
/// {@endtemplate}
@immutable
class MemoryLimitsDto {
  /// {@macro memory_limits_dto}
  const new({
    required this.defaultMemory,
    required this.min,
    required this.max,
  });

  /// Parses the `GET /api/limits` response body:
  /// `{"memory": {"default": ..., "min": ..., "max": ...}}`.
  ///
  /// Throws a [FormatException] when [json] does not have the expected shape.
  factory fromJson(Map<String, dynamic> json) {
    final memory = json['memory'];
    if (memory is! Map<String, dynamic>) {
      throw const FormatException('Expected "memory" to be an object');
    }
    return MemoryLimitsDto(
      defaultMemory: _int(memory, 'default'),
      min: _int(memory, 'min'),
      max: _int(memory, 'max'),
    );
  }

  static int _int(Map<String, dynamic> json, String key) {
    final value = json[key];
    if (value is! int) {
      throw FormatException('Expected "$key" to be an integer');
    }
    return value;
  }

  /// The limit of containers created without one; `0` means unlimited.
  final int defaultMemory;

  /// The smallest limit accepted.
  final int min;

  /// The largest limit accepted; `0` means no maximum.
  final int max;

  @override
  bool operator ==(Object other) =>
      other is MemoryLimitsDto &&
      other.defaultMemory == defaultMemory &&
      other.min == min &&
      other.max == max;

  @override
  int get hashCode => Object.hash(defaultMemory, min, max);

  @override
  String toString() =>
      'MemoryLimitsDto(defaultMemory: $defaultMemory, min: $min, max: $max)';
}
