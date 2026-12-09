import 'package:meta/meta.dart';

/// {@template user}
/// The signed in user.
/// {@endtemplate}
@immutable
class User {
  /// {@macro user}
  const new({required this.username});

  /// The username of the signed in user.
  final String username;

  @override
  bool operator ==(Object other) => other is User && other.username == username;

  @override
  int get hashCode => username.hashCode;

  @override
  String toString() => 'User(username: $username)';
}
