# termote_api_client

Data layer of the Termote web portal: the HTTP and WebSocket clients for the
Termote API.
See [docs/ARCHITECTURE.md](../../../docs/ARCHITECTURE.md), "Web portal".

## Usage

```dart
import 'package:http/http.dart' as http;
import 'package:termote_api_client/termote_api_client.dart';

final client = TermoteApiClient(httpClient: http.Client());

await client.login(username: 'admin', password: 'secret');
final user = await client.me(); // AuthUser(username: admin)
await client.logout();

final containers = await client.listContainers();
final dev = await client.createContainer(name: 'dev', image: 'ubuntu:24.04');
await client.pauseContainer(dev.id);
await client.resumeContainer(dev.id);
await client.deleteContainer(dev.id);
```

The payloads are described in [docs/ARCHITECTURE.md](../../../docs/ARCHITECTURE.md),
"Containers payloads".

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

## Terminal socket

`TerminalSocketClient` connects to `GET /api/containers/{id}/terminal`:

```dart
final terminal = TerminalSocketClient();
final channel = await terminal.connect('abc123', cols: 120, rows: 40);
```

Browsers need an absolute WebSocket URL, so it is built from the page origin
(`Uri.base`): `https` pages use `wss`, anything else `ws`. Pass `baseUrl` to
target another origin, as with `TermoteApiClient`. The session cookie is sent
with the upgrade request. A failed handshake throws `NetworkException`; browsers
don't expose the HTTP status of a refused upgrade.

The protocol is documented in [docs/ARCHITECTURE.md](../../../docs/ARCHITECTURE.md),
"Terminal bridge". Use `terminal_repository` instead of the raw channel.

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
