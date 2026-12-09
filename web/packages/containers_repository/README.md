# containers_repository

Repository layer of the Termote web portal: lists, creates, pauses, resumes and
deletes the containers managed by Termote, mapping the API DTOs to the
`Container` domain model. See [docs/ARCHITECTURE.md](../../../docs/ARCHITECTURE.md),
"Web portal".

## Usage

```dart
import 'package:containers_repository/containers_repository.dart';
import 'package:termote_api_client/termote_api_client.dart';

final repository = ContainersRepository(apiClient: termoteApiClient);

final containers = await repository.listContainers();
final dev = await repository.createContainer(name: 'dev'); // default image
await repository.pauseContainer(dev.id);
await repository.resumeContainer(dev.id);
await repository.deleteContainer(dev.id);
```

`Container` clashes with Flutter's `Container` widget: import this package with
a prefix or `hide` one of them where both are needed.

## Status

| API status | `ContainerStatus` |
| --- | --- |
| `running` | `running` |
| `stopped` | `stopped` |
| anything else | `unknown` |

## Failures

Every method throws a `ContainersFailure` (its `error` holds the underlying
`TermoteApiException`):

| Failure | When |
| --- | --- |
| `ContainerNameConflictFailure` | `409`: the name is already in use |
| `InvalidContainerFailure` | `400`: the API rejected the request (`message` gives the reason) |
| `ContainerNotFoundFailure` | `404`: unknown or unmanaged container |
| `ContainersUnauthorizedFailure` | `401`: no valid session |
| `ContainersNetworkFailure` | The API could not be reached |
| `ContainersUnknownFailure` | Anything else |

## Running tests

```sh
very_good test --coverage --min-coverage 100
```
