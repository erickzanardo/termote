import 'package:meta/meta.dart';

/// {@template auth_user}
/// The authenticated user, as returned by `GET /api/auth/me`.
/// {@endtemplate}
@immutable
class AuthUser {
  /// {@macro auth_user}
  const new({required this.username});

  /// Builds an [AuthUser] from its JSON representation.
  ///
  /// Throws a [FormatException] when [json] does not have the expected shape.
  factory fromJson(Map<String, dynamic> json) {
    final username = json['username'];
    if (username is! String) {
      throw const FormatException('Expected "username" to be a string');
    }
    return AuthUser(username: username);
  }

  /// The username of the signed in user.
  final String username;

  /// The JSON representation of this user.
  Map<String, dynamic> toJson() => {'username': username};

  @override
  bool operator ==(Object other) =>
      other is AuthUser && other.username == username;

  @override
  int get hashCode => username.hashCode;

  @override
  String toString() => 'AuthUser(username: $username)';
}
