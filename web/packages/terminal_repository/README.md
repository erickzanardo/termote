# terminal_repository

Repository layer of the Termote web portal: opens shells in containers and hides
the terminal socket protocol behind `TerminalSession`. See
[docs/ARCHITECTURE.md](../../../docs/ARCHITECTURE.md), "Terminal bridge".

## Usage

```dart
import 'package:terminal_repository/terminal_repository.dart';
import 'package:termote_api_client/termote_api_client.dart';

final repository = TerminalRepository(client: TerminalSocketClient());

final session = await repository.openSession('abc123', cols: 120, rows: 40);

session.output.listen(terminal.writeBytes); // raw bytes from the shell
session.write('ls -la\n');                  // String or List<int>
session.resize(100, 30);                    // JSON text frame

final closure = await session.closed;       // or: await session.close()
print(closure.reason);                      // closedByClient, sessionEnded, connectionLost
```

- `output` buffers until it is listened to and ends when the session closes.
  Multi-byte UTF-8 characters can be split across events: decode with a chunked
  decoder (`const Utf8Decoder(allowMalformed: true).startChunkedConversion(...)`),
  never with `utf8.decode` per event.
- `closed` completes with a `TerminalClosure`: the reason, plus the WebSocket
  close code and message. A normal close (`1000`) by the server is
  `sessionEnded`; any other code, a dropped socket or a socket error is
  `connectionLost`.
- `write` and `resize` do nothing once the session is closed.
- `openSession` throws `TerminalConnectionFailure` when the socket cannot be
  opened. Each call starts a new shell.

## Running tests

```sh
very_good test --coverage --min-coverage 100
```
