import 'package:containers_repository/containers_repository.dart';

/// Why a memory limit typed by the user is not accepted.
enum MemoryInputError {
  /// The text is not a size.
  invalid,

  /// The size is below the minimum.
  tooSmall,

  /// The size is above the maximum.
  tooLarge,
}

/// Checks the memory limit typed as [text] against [limits].
///
/// Returns `null` when it is accepted.
MemoryInputError? validateMemory(String text, MemoryLimits limits) {
  final bytes = MemorySize.parse(text);
  if (bytes == null) return MemoryInputError.invalid;
  if (bytes < limits.min) return MemoryInputError.tooSmall;
  if (limits.max > 0 && bytes > limits.max) return MemoryInputError.tooLarge;
  return null;
}

/// The sizes offered as presets, in bytes.
const List<int> memoryPresets = [
  512 * MemorySize.mb,
  MemorySize.gb,
  2 * MemorySize.gb,
  4 * MemorySize.gb,
];
