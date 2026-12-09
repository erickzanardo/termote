# Development guide

How to run the Go server and the Flutter web app on your machine. For the
design, API and terminal protocol, see [ARCHITECTURE.md](ARCHITECTURE.md).

## Prerequisites

- [Go](https://go.dev/dl/), at the version in `server/go.mod` or newer.
- [Flutter](https://docs.flutter.dev/get-started/install), stable channel, at
  a version matching the `environment` constraints in `web/pubspec.yaml`.
- Docker, with the daemon running. The server talks to it through the usual
  Docker environment (`DOCKER_HOST`, or the default socket).
- Optional: [Very Good CLI](https://cli.vgv.dev/) (`dart pub global activate very_good_cli`)
  to run the web tests the way CI does.

## Repository layout

```
server/   Go module: cmd/termote, internal/{auth,config,containers,httpapi,terminal}
web/      Flutter web app (lib/) and its packages (packages/)
docs/     Architecture, self-hosting and development docs
```

## Run the server

From `server/`:

```sh
cd server
TERMOTE_USERNAME=admin \
TERMOTE_PASSWORD=dev \
TERMOTE_COOKIE_INSECURE=true \
TERMOTE_DEV_CORS_ORIGIN=http://localhost:3000 \
go run ./cmd/termote
```

- The server listens on `:8080` (`TERMOTE_LISTEN_ADDR`).
- `TERMOTE_COOKIE_INSECURE=true` lets the session cookie work over plain HTTP.
- `TERMOTE_DEV_CORS_ORIGIN` lets the Flutter dev server, on another port, call
  the API and open terminal WebSockets with the session cookie. Only localhost
  origins are accepted.
- Static files are served from `server/static` by default
  (`TERMOTE_STATIC_DIR`), which holds a placeholder page.

The server creates real containers through your local Docker, labeled
`termote.managed=true`. Remove them when you are done, from the app or with:

```sh
docker rm -f $(docker ps -aq --filter label=termote.managed=true)
```

Both development settings make the server log a warning at startup. Never use
them in production; see [SELF_HOSTING.md](SELF_HOSTING.md#local-development-only).

## Run the web app

### With hot reload (dev CORS mode)

With the server above running, from `web/`:

```sh
cd web
flutter run -d chrome --web-port 3000 \
  -t lib/main_development.dart \
  --dart-define=TERMOTE_API_URL=http://localhost:8080
```

`TERMOTE_API_URL` points the development entrypoint at the server. The port
passed to `--web-port` must match `TERMOTE_DEV_CORS_ORIGIN`.

### Served by the Go server

To check the app the way it runs in production, on a single origin, build it
and let the server serve it. No CORS setting is needed:

```sh
(cd web && flutter build web -t lib/main_production.dart)
cd server
TERMOTE_USERNAME=admin \
TERMOTE_PASSWORD=dev \
TERMOTE_COOKIE_INSECURE=true \
TERMOTE_STATIC_DIR=../web/build/web \
go run ./cmd/termote
```

Then open <http://localhost:8080>.

### The whole stack in Docker

To test the production image, Caddy included:

```sh
cp .env.example .env   # keep TERMOTE_DOMAIN=localhost
docker compose up -d --build
```

and open <https://localhost> (Caddy uses its internal CA, so expect a
certificate warning).

## Tests and checks

These are what CI runs (see [ARCHITECTURE.md](ARCHITECTURE.md#ci)).

Server, from `server/`:

```sh
go test -race ./...
golangci-lint run
```

Web app, from `web/` (each package under `web/packages/` is checked the same
way from its own directory):

```sh
dart format --set-exit-if-changed .
flutter analyze
dart run bloc_tools:bloc lint .
very_good test --coverage --min-coverage 100
```

The web app and its packages must keep 100% test coverage.

Docker image:

```sh
docker build .
```
