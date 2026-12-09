part of 'create_container_cubit.dart';

enum CreateContainerStatus { initial, inProgress, success, failure }

/// Why creating the container failed.
enum CreateContainerError {
  conflict,
  invalid,

  /// The image does not exist, or the registry requires credentials for it.
  imageNotFound,

  /// The image could not be pulled: a registry or network error.
  imagePull,
  network,
  unauthorized,
  unknown,
}

final class CreateContainerState extends Equatable {
  const new({
    this.name = '',
    this.image = '',
    this.status = CreateContainerStatus.initial,
    this.error,
    this.errorMessage,
    this.container,
  });

  /// Names the server accepts: it checks the same pattern.
  static final _namePattern = RegExp(r'^[a-zA-Z0-9][a-zA-Z0-9_.-]{1,62}$');

  final String name;

  /// The image to create the container from; blank for the server default.
  final String image;

  final CreateContainerStatus status;

  /// Set when [status] is [CreateContainerStatus.failure].
  final CreateContainerError? error;

  /// The reason the server gave for rejecting the request, when it gave one.
  final String? errorMessage;

  /// The created container, once [status] is
  /// [CreateContainerStatus.success].
  final Container? container;

  /// Whether [name] is a valid container name.
  bool get isNameValid => _namePattern.hasMatch(name.trim());

  /// Whether the form can be submitted now.
  bool get canSubmit =>
      isNameValid &&
      status != CreateContainerStatus.inProgress &&
      status != CreateContainerStatus.success;

  CreateContainerState copyWith({
    String? name,
    String? image,
    CreateContainerStatus? status,
    CreateContainerError? Function()? error,
    String? Function()? errorMessage,
    Container? container,
  }) {
    return CreateContainerState(
      name: name ?? this.name,
      image: image ?? this.image,
      status: status ?? this.status,
      error: error != null ? error() : this.error,
      errorMessage: errorMessage != null ? errorMessage() : this.errorMessage,
      container: container ?? this.container,
    );
  }

  @override
  List<Object?> get props => [
    name,
    image,
    status,
    error,
    errorMessage,
    container,
  ];
}
