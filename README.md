# Termote

Termote is a self-hosted web portal for creating Docker containers and working
inside them from a terminal in your browser. You install it on your own server
and start it with one `docker compose up`.

- Log in to the web portal as a single user, with credentials from env vars.
- See every container Termote manages, and create, pause, resume, clone,
  delete or open them. A clone gets a copy of the source's files.
- Open a container in a full terminal (bash, or `sh` if bash is missing) that
  runs in the browser.
- Split the terminal into tiles, side by side or stacked. Each tile is its own
  shell, and a tile closes when its shell exits.

  | Action | macOS | Linux / Windows |
  |---|---|---|
  | Split side by side (new tile to the right) | Cmd+Shift+V | Alt+Shift+V |
  | Split stacked (new tile below) | Cmd+Shift+S | Alt+Shift+S |
  | Focus left / down / up / right | Cmd+Shift+H / J / K / L | Alt+Shift+H / J / K / L |

  Clicking a tile focuses it too, and the terminal menu lists the shortcuts.
  Some browsers keep a few of these keys for themselves; see
  [Terminal tiling](docs/ARCHITECTURE.md#terminal-tiling).
- Leaving the terminal page, or closing or reloading its tab, asks first
  while a shell is connected, since leaving ends it.

> **Security warning.** Termote mounts the host's Docker socket, which gives
> it root on the host. Anyone who can log in to Termote controls the server.
> Read [Security](#security) before you expose it to the internet.

## Screenshots

| Login | Containers | Terminal |
| --- | --- | --- |
| [![Login page](docs/images/login.png)](docs/images/login.png) | [![Containers list](docs/images/containers.png)](docs/images/containers.png) | [![Terminal in the browser](docs/images/terminal.png)](docs/images/terminal.png) |

## Requirements

- A Linux server (a VPS works) with [Docker Engine](https://docs.docker.com/engine/install/)
  and the [Docker Compose plugin](https://docs.docker.com/compose/install/) (v2).
- For HTTPS with the bundled Caddy proxy: a domain name pointing at the server,
  with ports 80 and 443 reachable from the internet.

## Install

```sh
git clone https://github.com/erickzanardo/termote.git
cd termote
cp .env.example .env
```

Edit `.env`. At minimum, set:

- `TERMOTE_USERNAME` and `TERMOTE_PASSWORD`: your login. Use a long random
  password, such as the output of `openssl rand -base64 24`.
- `TERMOTE_DOMAIN`: the domain that points at this server.

Then build and start the stack:

```sh
docker compose up -d --build
```

The first build compiles the Flutter web app and the Go server, so it takes a
few minutes. Caddy then gets a TLS certificate for `TERMOTE_DOMAIN`, and
Termote is available at `https://<TERMOTE_DOMAIN>`.

To try Termote on your own machine, leave `TERMOTE_DOMAIN=localhost` and open
<https://localhost>. Caddy uses its own local certificate authority, so your
browser shows a certificate warning.

### Updating

```sh
git pull
docker compose up -d --build
```

Sessions are kept in memory, so you have to log in again after a restart.
Containers created by Termote keep running and their files are kept.

## Configuration

All settings live in `.env`. See the
[configuration reference](docs/SELF_HOSTING.md#configuration-reference) for
every variable.

| Variable | Default | Description |
| --- | --- | --- |
| `TERMOTE_USERNAME` | (required) | Login username. |
| `TERMOTE_PASSWORD` | (required) | Login password. |
| `TERMOTE_DOMAIN` | (required with Caddy) | Domain Caddy serves and gets a certificate for. |
| `COMPOSE_PROFILES` | `caddy` | Leave empty to run your own reverse proxy instead of Caddy. |
| `TERMOTE_DEFAULT_IMAGE` | `ubuntu:24.04` | Image for new containers when none is given. |
| `TERMOTE_CONTAINER_MEMORY` | no limit | Default memory limit for new containers, such as `512m` or `1g`. |
| `TERMOTE_CONTAINER_MEMORY_MAX` | no maximum | Largest memory limit users may pick for a container. |
| `TERMOTE_CONTAINER_CPUS` | no limit | CPU limit for new containers, such as `0.5` or `2`. |
| `TERMOTE_SESSION_TTL` | `24h` | How long a login lasts, such as `30m` or `168h`. |

### Using your own reverse proxy

If a reverse proxy such as nginx or Traefik already runs on the server, turn
Caddy off with `COMPOSE_PROFILES=` and point your proxy at `termote:8080`. See
[Running without Caddy](docs/SELF_HOSTING.md#running-without-caddy) for the
WebSocket and `X-Forwarded-For` settings it needs, and an nginx example. If it
is Caddy, see [Using an existing Caddy](docs/SELF_HOSTING.md#using-an-existing-caddy).

## Security

Termote gives whoever logs in a shell on your server. Treat it like SSH access
to the host.

- **The Docker socket is root on the host.** Termote mounts
  `/var/run/docker.sock` to manage containers. Anyone who controls Docker can
  start a privileged container, mount the host's filesystem and take over the
  machine. A Termote login, or a bug in Termote, is therefore root on the host.
  Only install Termote on a server you are willing to trust it with, ideally
  one dedicated to it.
- **Use strong credentials.** Set a long random `TERMOTE_PASSWORD` and keep
  `.env` private (`chmod 600 .env`). Login attempts are rate limited per client
  IP, but that does not replace a strong password.
- **Always use HTTPS.** The session cookie is marked `Secure`, so logins only
  work over HTTPS, and your password and terminal traffic must never cross the
  network unencrypted. The bundled Caddy proxy handles certificates for you.
- **Never expose the `termote` service directly.** In `docker-compose.yml`,
  `termote` publishes no ports, and only the reverse proxy can reach it. Do not
  add a public `ports:` mapping to it. If your own proxy needs a port, publish
  it on loopback only (`127.0.0.1:8080:8080`).
- **Containers are not a sandbox.** Containers created by Termote run on a
  separate `termote-workloads` network, but they share the host's kernel.
  Do not run untrusted code in them as if they were virtual machines.

See [Security](docs/SELF_HOSTING.md#security) in the self-hosting guide for
details.

### Reporting a vulnerability

**Never report a vulnerability in a public issue or pull request.** Because
Termote has root access to its host, a public report hands attackers a way
into every install before a fix exists. Report it privately through
[GitHub's private vulnerability reporting](https://github.com/erickzanardo/termote/security/advisories/new).
[SECURITY.md](SECURITY.md) explains the process.

## Documentation

- [Self-hosting guide](docs/SELF_HOSTING.md): configuration reference, running
  without Caddy, security, troubleshooting.
- [Development guide](docs/DEVELOPMENT.md): running the server and the Flutter
  app locally.
- [Architecture](docs/ARCHITECTURE.md): design decisions, API and terminal
  protocol.
- [Contributing](CONTRIBUTING.md).
- [Security policy](SECURITY.md): how to report a vulnerability privately.

## License

Termote is released under the [MIT License](LICENSE).
