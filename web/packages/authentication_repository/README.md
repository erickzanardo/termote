# authentication_repository

Repository layer of the Termote web portal: owns the authentication status and
the signed in user, on top of `termote_api_client`.
See [docs/ARCHITECTURE.md](../../../docs/ARCHITECTURE.md), "Web portal".

## Usage

```dart
import 'package:authentication_repository/authentication_repository.dart';
import 'package:http/http.dart' as http;
import 'package:termote_api_client/termote_api_client.dart';

final repository = AuthenticationRepository(
  apiClient: TermoteApiClient(httpClient: http.Client()),
);

repository.status.listen(print); // AuthStatus.unknown, then every change

await repository.restoreSession(); // At startup: checks GET /api/auth/me
await repository.logIn(username: 'admin', password: 'secret');
print(repository.currentUser); // User(username: admin)
await repository.logOut();
```

`status` emits the current status as soon as it is listened to, then every
change. It starts as `AuthStatus.unknown` until `restoreSession`, `logIn` or
`logOut` resolves it.

## Failures

Every error is an `AuthenticationFailure` carrying the underlying `error`:

| Failure | When |
| --- | --- |
| `InvalidCredentialsFailure` | `logIn` with a wrong username or password |
| `TooManyAttemptsFailure` | Login rate limited |
| `NetworkFailure` | The server could not be reached |
| `ServerFailure` | Unexpected server error or malformed response |

- `restoreSession` treats a missing or expired session as
  `unauthenticated`, without throwing. Any other error also leaves the status
  `unauthenticated` (so the app is never stuck on `unknown`) and throws.
- `logIn` and `logOut` leave the status unchanged when they throw.
- `logOut` treats an already expired session as a successful logout.

## Running tests

```sh
very_good test --coverage --min-coverage 100
```
