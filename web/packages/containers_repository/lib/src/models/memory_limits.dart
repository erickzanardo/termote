import 'package:containers_repository/containers_repository.dart';
import 'package:meta/meta.dart';

/// {@template memory_limits}
/// The memory limits a container may be given, in bytes.
/// {@endtemplate}
@immutable
class MemoryLimits {
  /// {@macro memory_limits}
  const new({required this.defaultMemory, required this.min, this.max = 0});

  /// The limits assumed when the server's are unknown: Docker's minimum and
  /// no maximum, with an unlimited default.
  static const fallback = MemoryLimits(
    defaultMemory: 0,
    min: 6 * MemorySize.mb,
  );

  /// The limit of containers created without one; `0` means unlimited.
  final int defaultMemory;

  /// The smallest limit accepted.
  final int min;

  /// The largest limit accepted; `0` means no maximum.
  final int max;

  /// Whether [memory] bytes is an accepted limit.
  bool accepts(int memory) => memory >= min && (max == 0 || memory <= max);

  @override
  bool operator ==(Object other) =>
      other is MemoryLimits &&
      other.defaultMemory == defaultMemory &&
      other.min == min &&
      other.max == max;

  @override
  int get hashCode => Object.hash(defaultMemory, min, max);

  @override
  String toString() =>
      'MemoryLimits(defaultMemory: $defaultMemory, min: $min, max: $max)';
}
