part of 'change_memory_cubit.dart';

enum ChangeMemoryStatus { initial, inProgress, success, failure }

/// Why changing the memory limit failed.
enum ChangeMemoryError { invalid, notFound, network, unauthorized, unknown }

final class ChangeMemoryState extends Equatable {
  const new({
    required this.container,
    required this.memory,
    this.memoryLimits = MemoryLimits.fallback,
    this.status = ChangeMemoryStatus.initial,
    this.error,
    this.errorMessage,
  });

  /// The container whose limit is changed, as updated once [status] is
  /// [ChangeMemoryStatus.success].
  final Container container;

  /// The new memory limit as typed.
  final String memory;

  final MemoryLimits memoryLimits;

  final ChangeMemoryStatus status;

  /// Set when [status] is [ChangeMemoryStatus.failure].
  final ChangeMemoryError? error;

  /// The reason the server gave for rejecting the request, when it gave one.
  final String? errorMessage;

  /// Why [memory] is not accepted, or `null` when it is or is blank.
  MemoryInputError? get memoryError =>
      memory.trim().isEmpty ? null : validateMemory(memory, memoryLimits);

  /// Whether [memory] is below the current limit, or is the first limit of
  /// an unlimited container: processes using more may be killed.
  bool get isLowering {
    final bytes = MemorySize.parse(memory);
    if (bytes == null) return false;
    return container.memory == 0 || bytes < container.memory;
  }

  /// Whether the form can be submitted now.
  bool get canSubmit {
    final bytes = MemorySize.parse(memory);
    return bytes != null &&
        memoryError == null &&
        bytes != container.memory &&
        status != ChangeMemoryStatus.inProgress &&
        status != ChangeMemoryStatus.success;
  }

  ChangeMemoryState copyWith({
    Container? container,
    String? memory,
    MemoryLimits? memoryLimits,
    ChangeMemoryStatus? status,
    ChangeMemoryError? Function()? error,
    String? Function()? errorMessage,
  }) {
    return ChangeMemoryState(
      container: container ?? this.container,
      memory: memory ?? this.memory,
      memoryLimits: memoryLimits ?? this.memoryLimits,
      status: status ?? this.status,
      error: error != null ? error() : this.error,
      errorMessage: errorMessage != null ? errorMessage() : this.errorMessage,
    );
  }

  @override
  List<Object?> get props => [
    container,
    memory,
    memoryLimits,
    status,
    error,
    errorMessage,
  ];
}
