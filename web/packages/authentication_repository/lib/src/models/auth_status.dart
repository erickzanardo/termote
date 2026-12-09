/// The authentication status of the web portal.
enum AuthStatus {
  /// The session has not been checked yet.
  unknown,

  /// A user is signed in.
  authenticated,

  /// No user is signed in.
  unauthenticated,
}
