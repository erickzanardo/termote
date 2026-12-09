/// {@template termote_api_exception}
/// Base class for every error thrown by the Termote API client.
/// {@endtemplate}
sealed class TermoteApiException implements Exception {
  /// {@macro termote_api_exception}
  const new();
}

/// {@template unauthorized_exception}
/// Thrown when the API answers `401`: bad credentials or no valid session.
/// {@endtemplate}
final class UnauthorizedException extends TermoteApiException {
  /// {@macro unauthorized_exception}
  const new();

  @override
  String toString() => 'UnauthorizedException()';
}

/// {@template too_many_requests_exception}
/// Thrown when the API answers `429`, e.g. too many login attempts.
/// {@endtemplate}
final class TooManyRequestsException extends TermoteApiException {
  /// {@macro too_many_requests_exception}
  const new();

  @override
  String toString() => 'TooManyRequestsException()';
}

/// {@template server_exception}
/// Thrown when the API answers with any other non-successful status code.
/// {@endtemplate}
final class ServerException extends TermoteApiException {
  /// {@macro server_exception}
  const new({required this.statusCode, this.message});

  /// The HTTP status code of the response.
  final int statusCode;

  /// The `error` message from the response body, when present.
  final String? message;

  @override
  String toString() =>
      'ServerException(statusCode: $statusCode, message: $message)';
}

/// {@template network_exception}
/// Thrown when the request could not reach the API.
/// {@endtemplate}
final class NetworkException extends TermoteApiException {
  /// {@macro network_exception}
  const new(this.error);

  /// The underlying error.
  final Object error;

  @override
  String toString() => 'NetworkException($error)';
}

/// {@template malformed_response_exception}
/// Thrown when a successful response body cannot be decoded.
/// {@endtemplate}
final class MalformedResponseException extends TermoteApiException {
  /// {@macro malformed_response_exception}
  const new(this.error);

  /// The underlying decoding error.
  final Object error;

  @override
  String toString() => 'MalformedResponseException($error)';
}
