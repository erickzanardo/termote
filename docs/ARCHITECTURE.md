# Termote — Architecture (MVP)

Termote is a self-hosted platform to create containers and access them through a
terminal in the browser. It is installed from source on a VPS/server and started
with a single `docker compose up`.

## MVP scope

- Authenticate on the web portal (single user, credentials from env vars).
- Home page lists all Termote containers; from there the user can create,
  pause/resume, delete, or open a container.
- Opening a container navigates to a terminal page connected to a shell inside it.

## Decisions

| Topic | Decision |
|---|---|
| Web portal | Flutter web, following Very Good Ventures' layered architecture |
| Backend | Go, using the official Docker SDK |
| Persistence | None for the MVP: Docker is the source of truth (containers are labeled) |
| Auth | Single user via `TERMOTE_USERNAME` / `TERMOTE_PASSWORD`, HttpOnly session cookie |
| Pause / Resume | `docker stop` / `docker start`: frees CPU and RAM, keeps the filesystem |
| Images | Free-form image name, defaulting to `TERMOTE_DEFAULT_IMAGE` |
| TLS | Caddy reverse proxy with automatic HTTPS |

## High-level architecture

```
                  ┌──────────────────────── docker compose ────────────────────────┐
 Browser ──HTTPS──▶  caddy (TLS, reverse proxy)                                    │
                  │      │                                                          │
                  │      ▼                                                          │
                  │  termote (single image)                                         │
                  │   ├─ serves the Flutter web build (static files)                │
                  │   ├─ REST API   /api/...                                        │
                  │   └─ WebSocket  /api/containers/{id}/terminal                   │
                  │      │                                                          │
                  │      ▼  /var/run/docker.sock                                    │
                  │  Docker Engine ──▶ user containers (label termote.managed=true) │
                  └─────────────────────────────────────────────────────────────────┘
```

- **Single app image + Caddy.** A multi-stage Dockerfile builds the Flutter web
  app, builds the Go binary, and ships both in one small runtime image. The UI and
  API share the same origin, so there is no CORS and cookies just work.
- **No database.** Every container created by Termote gets the label
  `termote.managed=true`. Listing filters by that label; name, image, status and
  creation date all come from Docker.
- **Caddy** obtains certificates automatically for `TERMOTE_DOMAIN`. Users who
  already run their own reverse proxy can disable it via a compose profile.

## Configuration

```
TERMOTE_USERNAME=admin
TERMOTE_PASSWORD=change-me
TERMOTE_DOMAIN=termote.example.com
TERMOTE_DEFAULT_IMAGE=ubuntu:24.04
TERMOTE_CONTAINER_MEMORY=1g        # optional default limits
TERMOTE_CONTAINER_CPUS=1
TERMOTE_CONTAINER_MEMORY_MAX=4g    # optional largest memory limit users may pick

# Optional auth settings
TERMOTE_SESSION_TTL=24h            # session lifetime
TERMOTE_TRUST_PROXY=true           # rate-limit by last X-Forwarded-For entry (always on in compose)
TERMOTE_COOKIE_INSECURE=false      # true only for local dev over plain HTTP
TERMOTE_DEV_CORS_ORIGIN=           # e.g. http://localhost:3000 (localhost only)
```

## Backend (Go)

### API

| Method | Path | Notes |
|---|---|---|
| POST | `/api/auth/login` | `{username, password}` → sets session cookie |
| POST | `/api/auth/logout` | Clears the session |
| GET | `/api/auth/me` | Used at app start to restore the session |
| GET | `/api/containers` | Managed containers only |
| POST | `/api/containers` | `{name, image?, memory?}` → pulls the image if missing, creates and starts |
| PATCH | `/api/containers/{id}` | `{memory}` → changes the memory limit, keeping files and processes |
| POST | `/api/containers/{id}/pause` | `docker stop` |
| POST | `/api/containers/{id}/resume` | `docker start` (or unpause, if frozen with `docker pause`) |
| POST | `/api/containers/{id}/clone` | `{name?}` → `docker commit`, then creates and starts a copy with the same limits |
| DELETE | `/api/containers/{id}` | Force remove, with anonymous volumes (and its clone image, if unused) |
| GET (WS) | `/api/containers/{id}/terminal` | Interactive shell |
| GET | `/api/limits` | Memory limits users may pick |

### Containers payloads

All bodies are JSON. Every endpoint reports errors the same way:

```json
{"error": {"code": "image_not_found", "message": "image \"nope:1\" not found, or it requires registry credentials"}}
```

`code` is stable and meant for clients to branch on; `message` is for people
and may change. Codes are defined in `server/internal/apierror`; any request
without a valid session answers `401` `unauthorized`, which the web app treats
as "session expired" and sends the user back to `/login`.

A container is serialized as:

```json
{
  "id": "4f1c…",
  "name": "dev",
  "image": "ubuntu:24.04",
  "status": "running",
  "createdAt": "2026-12-09T10:30:00Z",
  "memory": 1073741824
}
```

`status` is `running` or `stopped`; Docker's `exited` and `created` states are
reported as `stopped`, and any other state (e.g. `restarting`, `dead`) is passed
through as is. `createdAt` is RFC 3339 in UTC, with a `Z` or offset. `memory`
is the memory limit in bytes, `0` for none.

Memory limits are numbers of bytes, from `6291456` (6 MiB, Docker's minimum)
up to `TERMOTE_CONTAINER_MEMORY_MAX` when set. `POST /api/containers` uses
`TERMOTE_CONTAINER_MEMORY` when `memory` is absent; `0` is refused, so
"no limit" is only reachable through the default. `GET /api/limits` answers
`{"memory": {"default": …, "min": 6291456, "max": …}}`, with `0` for an
unlimited default or no maximum.

`PATCH /api/containers/{id}` calls Docker's container update: it works on
running and stopped containers, needs no restart and leaves the filesystem
alone. A running container gets the new limit at once (its cgroup's
`memory.max`), a stopped one at its next start. A limit lower than what the
container uses is accepted: on cgroup v2, the kernel reclaims memory and kills
processes when it cannot, which the web app warns about. On cgroup v1, the
kernel refuses the limit when it cannot reclaim enough memory, and the request
answers `400 invalid_memory` ("the container uses more memory than this
limit").

Memory limits come without swap: `MemorySwap` is set equal to `Memory`, on
create and on update. Setting both on update is also required: when only
`Memory` was set at creation, Docker set the swap limit to twice that, and it
refuses a memory limit above the swap limit.

`POST /api/containers/{id}/clone` takes an optional `{"name": "…"}` (the body
may be omitted). Without a name, the clone is called `<source>-copy`, or
`<source>-copy-2` and so on when taken; names are shared with unmanaged
containers, so those count too. The server:

1. runs `docker commit` on the source, with `pause` on, into a clone image
   tagged `termote-clone/<name>:<timestamp>` and labeled
   `termote.managed=true`. A running source is frozen while its files are
   copied and unpaused right after: it is not restarted, so its shells stay
   connected. A stopped source stays stopped;
2. creates and starts the clone from that image like `POST /api/containers`
   does (`sleep infinity` entrypoint, `Init`, the workloads network, the
   managed label), with the source's memory, swap and CPU limits;
3. on any failure, removes the clone image and container it created. Docker
   completes a commit cut short by the 30-minute timeout anyway, usually
   after that removal: the server tries again in the background for about 80
   minutes, then logs a warning naming the image if it never showed up.

Only the filesystem is copied: running processes, open shells and memory are
not. `docker commit` skips volumes; Termote mounts none today, and copying
them would need more than this. Committing a big container can take minutes:
the server logs the start, and the end with the image size and duration. It
sets no write timeout, and the clone is detached from the request, so it
completes (or cleans up) even if the client gives up; a reverse proxy in front
must not time out the response sooner.

`DELETE /api/containers/{id}` also removes the container's image when it is a
labeled `termote-clone/` image no other container uses. Deleting a source
does not affect its clones, which have their own image. With Docker's classic
image store, an image that a clone of a clone is built on cannot be deleted
while the later clone exists: Docker only removes its tag, so it stays as a
dangling `<none>` image (the server logs `clone image untagged but kept`).
`docker image prune` removes it once that clone is gone. Docker's containerd
image store has no such dependency.

`{id}` accepts a container ID, an unambiguous ID prefix or a name. A container
without the `termote.managed=true` label answers `404` on every route, exactly
like one that does not exist.

| Route | Success | Errors |
|---|---|---|
| `GET /api/containers` | `200` `{"containers": [<container>…]}` | |
| `POST /api/containers` | `201` `<container>` | `400` invalid name, image or memory, `409` name in use, `422` image not found or private, `502` registry, pull or start failure |
| `PATCH /api/containers/{id}` | `200` `<container>` | `400` invalid body or memory (`invalid_memory`), including a limit below usage on cgroup v1, `404` |
| `POST /api/containers/{id}/pause` | `204` | `404` unknown or unmanaged id |
| `POST /api/containers/{id}/resume` | `204` | `404` |
| `POST /api/containers/{id}/clone` | `201` `<container>` | `400` invalid body or name, `404` unknown or unmanaged source, `409` name in use, `502` commit or start failure |
| `DELETE /api/containers/{id}` | `204` | `404` |
| `GET /api/limits` | `200` `{"memory": {"default", "min", "max"}}` | |

### Authentication

- Credentials compared in constant time; login attempts are rate limited.
- Sessions are opaque IDs stored in memory, sent as an **HttpOnly, Secure,
  SameSite=Strict** cookie. Restarting the server logs the user out (acceptable
  for a single user).
- Cookies (instead of a bearer token) are used because browsers cannot set
  custom headers on WebSocket connections; this way the terminal socket is
  authenticated exactly like the REST API.
- WebSocket upgrades validate the `Origin` header to prevent cross-site
  WebSocket hijacking.

### Terminal bridge

1. Create an exec with `Tty: true`, stdin attached, running `/bin/bash` and
   falling back to `/bin/sh`.
2. Attach to the exec (hijacked bidirectional stream).
3. Pump bytes between the stream and the WebSocket.
4. Protocol (`GET /api/containers/{id}/terminal`, optional `?cols=&rows=` for
   the initial size):
   - **Binary frames**: raw terminal I/O.
   - **Text frames**: JSON control messages, e.g.
     `{"type":"resize","cols":120,"rows":40}` → exec resize. Unknown types are
     ignored. When the shell exits the server sends
     `{"type":"exit","code":N}`.
   - **Close codes**: 1000 shell exited, 1001 server shutting down, 1007
     malformed control message, 1008 too much input pending for a shell that
     is not reading, 1011 stream to the shell failed.
   - The server pings every 30s so idle sessions survive proxies.
5. Closing the socket ends the shell. Docker does not end an exec when its
   attach stream closes, so the shell prints its PID first. On close the
   server sends `SIGHUP` (then `SIGCONT`) to every process in the shell's
   session, like a terminal hangup, using only `sh` builtins. Jobs end with
   bash, dash and busybox ash alike; `nohup` jobs and daemons survive.
   In the MVP each "open" starts a new session.

### Container creation

- Containers run `sleep infinity` with `init: true` so they stay alive without an
  attached session.
- Default CPU/memory limits are applied from env vars; the memory limit can
  be picked at creation and changed later (see above).
- Containers are attached to a dedicated `termote-workloads` network, isolated
  from the network the Termote app runs on.

### Security notes

Mounting `/var/run/docker.sock` effectively grants root on the host. This is
inherent to the product and must be stated clearly in the README. The `termote`
service should never expose ports directly — only Caddy is reachable.

## Web portal (Flutter, VGV layered architecture)

Created with `very_good create flutter_app`, using `very_good_analysis`, `bloc`,
`go_router`, `mocktail` and `bloc_test`, targeting 100% test coverage.

```
web/
  lib/
    app/            # App widget, router (auth-driven redirects), theme
    login/          # LoginBloc + view
    home/           # ContainersBloc, CreateContainerCubit, list view, create dialog
    terminal/       # TerminalBloc, tiling (TileLayoutCubit) + tiled view (xterm.dart)
  packages/
    termote_api_client/        # DATA: HTTP + WebSocket client, raw DTOs
    authentication_repository/ # REPOSITORY: login/logout/me, Stream<AuthStatus>
    containers_repository/     # REPOSITORY: list/create/pause/resume/delete, Container model
    terminal_repository/       # REPOSITORY: openSession(id) → TerminalSession
```

- **Data layer** — `termote_api_client` talks HTTP/WS using relative URLs
  (same origin).
- **Repository layer** — maps DTOs to domain models (`Container`,
  `ContainerStatus`) and hides the socket protocol behind `TerminalSession`
  (output stream, `write`, `resize`, `close`).
- **Business logic layer** — `AppBloc` (auth status, drives router redirects),
  `LoginBloc`, `ContainersBloc` (load/refresh/per-item actions),
  `CreateContainerCubit`, `TerminalBloc` (connecting/connected/disconnected/error).
- **Presentation layer** — login page; home page with the container list (status
  chip, pause/resume, delete with confirmation, open); terminal page.

### Terminal widget

Use [`xterm`](https://pub.dev/packages/xterm) (xterm.dart), which supports Flutter
web. If it falls short on web (IME/keyboard handling, performance), fall back to
xterm.js embedded through `HtmlElementView`, kept behind the same widget API.
This is the main UX risk and should be spiked at the start of M3.

### Terminal tiling

The terminal page can be split into tiles. Each tile is its own shell: it has
its own `TerminalBloc`, and so its own `TerminalSession` and WebSocket, and its
own `TerminalScreen`, which reports its own size to its shell.

- **Layout model** (`lib/terminal/tiling/`): `TileLayout` is an immutable tree
  of `TileSplit(axis, children)` and `TileLeaf(id)`. `TileLayoutCubit` holds
  it with the focused tile id, and handles `split`, `closeTile`, `focus`,
  `focusDirection` and `reset`. Splits are equal, with no draggable dividers.
- **Rendering**: `TerminalPageView` draws `layout.rects()` as a flat `Stack` of
  `Positioned` tiles keyed by tile id, with thin dividers on shared edges. A
  tile never changes parent when the layout changes, so its shell and
  scrollback survive splits and closes. The page owns each tile's
  `TerminalBloc` and `FocusNode`, opening a shell for each new tile and
  closing the shell of each removed one, and keeps the keyboard focus on the
  cubit's focused tile.
- **Closing**: when a tile's shell exits, the tile closes and the focus moves
  to a neighbour. Once the last one closes, a "The session ended." banner
  offers Reconnect, which starts over with a single tile. A tile whose shell
  failed to open, or whose connection dropped, stays open with a Retry banner.
  The app bar's Reconnect applies to the focused tile.
- **Minimum size**: a split that would leave a tile smaller than 20 columns ×
  5 rows is refused with a snackbar.
- **Shortcuts** (`tileShortcuts`): Cmd+Shift on macOS, Alt+Shift elsewhere,
  with V (side by side), S (stacked) and H/J/K/L (focus left/down/up/right).
  S rather than H for a stacked split, because with Shift held `h` and `H`
  are the same keypress. They are passed to xterm.dart's `TerminalView`
  shortcuts, which run before its input handler, so these keys never reach
  the shell. Copy and paste keep their keys.

**Browser limitation.** Flutter web calls `preventDefault()` on the key events
the app handles, which stops most browser actions on these keys. Browsers can
still keep some shortcuts to themselves, before the page sees them, for
example Chrome/Safari on macOS for Cmd+Shift+H (Home), Chrome on macOS for
Cmd+Shift+J (Downloads), Safari for Cmd+Shift+L (sidebar) and Cmd+Shift+S
(Save As), and Firefox for Ctrl/Cmd+Shift+S (screenshot). If a browser takes
one of them, installing Termote as a PWA usually avoids it.

### Leaving the terminal page

Leaving the terminal page ends every tile's shell, so it asks first while at
least one shell is connected. `TerminalLeaveGuard`
(`lib/terminal/leave_guard/`) is created with the router; the page tells it
whether any tile is connected, and it is consulted in two places:

- **In-app navigation**: the terminal route's `GoRoute.onExit` calls
  `confirmLeave`, which shows the "Leave terminal?" dialog (Stay is focused
  and is the answer on Esc). go_router calls `onExit` from `setNewRoutePath`
  for every location change, so the browser's back button and back
  gestures/shortcuts (the browser reports the previous location), `go` calls
  and redirects such as a logout all go through it. When the user stays, the
  location is not applied and Flutter's `Router` reports the terminal location
  back to the browser, so the URL returns to the terminal page; going back
  again works as before. The app bar's back arrow asks *before* calling
  `context.go`, then lets the next `onExit` through, so staying there touches
  no browser history at all.
- **Closing or reloading the tab**: a `beforeunload` listener
  (`BeforeUnloadPrompt`, a no-op outside the browser) is registered only
  while a shell is connected, and removed when none is or the page is
  disposed. Browsers show their own "Leave site?" prompt there; the text
  can't be changed.

Nothing asks when no shell is connected: while connecting, after the shell
exits or the connection drops, and once the last tile closed.

### Local development

Run `flutter run -d chrome` against the Go server in a dev mode that allows CORS
from localhost (with credentials), or build the web app and let Go serve it.

## Repository layout

```
termote/
  docker-compose.yml
  .env.example
  Caddyfile
  Dockerfile            # flutter build web → go build → minimal runtime image
  server/               # Go module: cmd/termote, internal/{auth,containers,terminal,httpapi}
  web/                  # Flutter app + packages/
  docs/
  .github/workflows/    # Flutter tests (VGV workflows), go test, docker build
```

Install flow: `git clone … && cp .env.example .env && docker compose up -d`.

## CI

Workflows live in `.github/workflows/` and run on pull requests and on pushes to
`main`:

| Workflow | Scope | What it runs |
| --- | --- | --- |
| `server.yml` | `server/**` | `go test -race ./...` and golangci-lint |
| `web.yml` | `web/**` except `web/packages/**` | VGV `flutter_package` workflow: format, analyze, bloc lint, tests at 100% coverage |
| `docker.yml` | every change | builds the root `Dockerfile` without pushing |

Each package added under `web/packages/<name>/` gets its own workflow,
`.github/workflows/<name>.yml`, scoped to that package's path:

```yaml
name: <name>

on:
  pull_request:
    paths:
      - "web/packages/<name>/**"
      - ".github/workflows/<name>.yml"
  push:
    branches:
      - main
    paths:
      - "web/packages/<name>/**"
      - ".github/workflows/<name>.yml"

jobs:
  build:
    uses: VeryGoodOpenSource/very_good_workflows/.github/workflows/flutter_package.yml@v2.1.0
    with:
      working_directory: web/packages/<name>
      min_coverage: 100
```

Use `dart_package.yml` instead of `flutter_package.yml` for pure Dart packages.
The app's `web.yml` ignores `web/packages/**`, so a package change only runs its own
workflow; if the app depends on the package, also add the package path to `web.yml`.

## Milestones

1. **M0 — Skeleton:** repo, Dockerfile, compose, Caddy, Go health endpoint, empty
   VGV Flutter app served by Go, CI.
2. **M1 — Auth:** login endpoint, sessions, middleware; login page, `AppBloc`,
   router guard.
3. **M2 — Containers:** create/list/pause/resume/delete API and home page.
4. **M3 — Terminal:** xterm.dart spike, WebSocket bridge, resize, terminal page.
5. **M4 — Hardening:** rate limiting, resource limits, error states, README with
   security notes, first tagged release.

## Post-MVP ideas

- Persistent terminal sessions (tmux inside containers).
- Volumes and data backups.
- Multi-user support (SQLite).
- Image presets / templates.
- Port forwarding to services running inside containers.
