# termote_api_client

Data layer of the Termote web portal: the HTTP client for the Termote API.
See [docs/ARCHITECTURE.md](../../../docs/ARCHITECTURE.md), "Web portal".

## Usage

```dart
import 'package:http/http.dart' as http;
import 'package:termote_api_client/termote_api_client.dart';

final client = TermoteApiClient(httpClient: http.Client());

await client.login(username: 'admin', password: 'secret');
final user = await client.me(); // AuthUser(username: admin)
await client.logout();
```

Requests use relative URLs (`/api/...`) by default, so the portal talks to the
server it was served from. Pass `baseUrl` to target another origin.

### Dev mode (API on another localhost port)

The session is an HttpOnly cookie managed by the browser. When the portal runs
with `flutter run -d chrome` and the API listens on a different port, inject a
`BrowserClient` that sends credentials:

```dart
import 'package:http/browser_client.dart';

final client = TermoteApiClient(
  httpClient: BrowserClient()..withCredentials = true,
  baseUrl: Uri.parse('http://localhost:8080'),
);
```

The server must allow CORS with credentials for that origin (see the server's
dev mode).

## Errors

Every error is a `TermoteApiException`:

| Exception | When |
| --- | --- |
| `UnauthorizedException` | `401`: bad credentials or no valid session |
| `TooManyRequestsException` | `429`: login rate limited |
| `ServerException` | Any other non-2xx status (`statusCode`, optional `message`) |
| `NetworkException` | The request did not reach the API |
| `MalformedResponseException` | A successful response could not be decoded |

## Running tests

```sh
very_good test --coverage --min-coverage 100
```
