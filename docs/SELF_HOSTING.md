# Self-hosting Termote

This guide covers running Termote in production. For a quick install, see the
[README](../README.md#install).

The stack in `docker-compose.yml` has two services:

- `termote`: one image holding the Go server and the Flutter web app. It talks
  to Docker through the host's Docker socket and publishes no ports.
- `caddy` (optional, compose profile `caddy`): the reverse proxy in front of
  `termote`. It terminates TLS and gets certificates automatically.

Both share the `termote-proxy` network. Containers created by Termote join a
separate `termote-workloads` network, which the server creates the first time
it creates a container, so they cannot reach the `termote` service.

## Configuration reference

Settings are read from `.env` in the repository root. Compose passes them to
the services; see [`.env.example`](../.env.example) for a commented template.
The server checks every value at startup and, if any is invalid, exits with a
message listing all problems (see `docker compose logs termote`).

### Login

| Variable | Default | Description |
| --- | --- | --- |
| `TERMOTE_USERNAME` | (required) | Username of the single user allowed to log in. Surrounding spaces are trimmed. |
| `TERMOTE_PASSWORD` | (required) | Password of that user, used exactly as written (spaces are kept). Use a long random value, such as `openssl rand -base64 24`. |
| `TERMOTE_SESSION_TTL` | `24h` | How long a login session lasts, as a Go duration such as `30m`, `12h` or `168h`. Days (`7d`) are not supported. |

### HTTPS and proxy

| Variable | Default | Description |
| --- | --- | --- |
| `TERMOTE_DOMAIN` | (required with Caddy) | Public domain name Caddy serves. Caddy gets and renews a certificate for it, so it must resolve to the server and ports 80 and 443 must be reachable. Use `localhost` to test locally with Caddy's internal CA. |
| `COMPOSE_PROFILES` | `caddy` | Compose profiles to enable. Set it to empty to skip Caddy and use your own reverse proxy (see [Running without Caddy](#running-without-caddy)). |

### Containers

| Variable | Default | Description |
| --- | --- | --- |
| `TERMOTE_DEFAULT_IMAGE` | `ubuntu:24.04` | Image used when a container is created without one. Any image reference Docker accepts, such as `debian:12` or `ghcr.io/org/image:tag`. |
| `TERMOTE_CONTAINER_MEMORY` | no limit | Memory limit applied to new containers, as a Docker-style size: `512m`, `1g`, or a number of bytes. Minimum `6m`. Leave empty for no limit. |
| `TERMOTE_CONTAINER_CPUS` | no limit | CPU limit applied to new containers, as a decimal number of CPUs such as `0.5` or `2`. Minimum `0.01`. Leave empty for no limit. |

Limits apply to containers created after the change; existing containers keep
the limits they were created with.

### Set by the compose file or the image

You do not set these in `.env` for a production install.

| Variable | Value | Description |
| --- | --- | --- |
| `TERMOTE_TRUST_PROXY` | `true` in compose (server default `false`) | Takes the client IP from the last `X-Forwarded-For` entry instead of the connection's address. The login rate limiter uses it. It is always on in compose, because `termote` is only reachable through a proxy there. |
| `TERMOTE_LISTEN_ADDR` | `:8080` | Address the server listens on. Set by the image. |
| `TERMOTE_STATIC_DIR` | `/srv/termote/web` | Directory holding the web app build. Set by the image. |

### Local development only

Never set these in production. See the [development guide](DEVELOPMENT.md).

| Variable | Default | Description |
| --- | --- | --- |
| `TERMOTE_COOKIE_INSECURE` | `false` | `true` drops the `Secure` attribute from the session cookie so logins work over plain HTTP. |
| `TERMOTE_DEV_CORS_ORIGIN` | (empty) | A localhost origin, such as `http://localhost:3000`, allowed to call the API cross-origin with credentials. Only `localhost`, `127.0.0.1` and `::1` are accepted. |

## Running without Caddy

If the server already runs a reverse proxy (nginx, Traefik, HAProxy, another
Caddy), you can use it instead of the bundled Caddy.

1. Set `COMPOSE_PROFILES=` (empty) in `.env` so the `caddy` service is
   skipped. `TERMOTE_DOMAIN` is then unused.
2. Make `termote:8080` reachable from your proxy, in one of two ways:
   - **Proxy in Docker:** attach your proxy container to the external
     `termote-proxy` network and proxy to `http://termote:8080`.
   - **Proxy on the host:** publish the port on loopback only, with a
     `docker-compose.override.yml` next to `docker-compose.yml`:

     ```yaml
     services:
       termote:
         ports:
           - "127.0.0.1:8080:8080"
     ```

     and proxy to `http://127.0.0.1:8080`. Never publish it as `8080:8080`,
     which listens on every interface.
3. Serve Termote over HTTPS only, and redirect HTTP to HTTPS.
4. Allow WebSocket upgrades. The terminal runs over a WebSocket at
   `/api/containers/{id}/terminal`. Your proxy must forward the `Upgrade` and
   `Connection` headers, and must not close idle connections in under 30
   seconds (the server pings every 30 seconds).
5. Forward the `Host` header unchanged. The server checks the WebSocket's
   `Origin` against the host the browser used, so a rewritten `Host` makes
   terminals fail to connect.
6. Set `X-Forwarded-For` safely (see below).
7. Optionally send the same response headers as the bundled
   [`Caddyfile`](../Caddyfile). `Cross-Origin-Opener-Policy: same-origin` and
   `Cross-Origin-Embedder-Policy: require-corp` let the Flutter app render with
   multiple threads, and `Strict-Transport-Security` keeps browsers on HTTPS.

### X-Forwarded-For

With `TERMOTE_TRUST_PROXY=true`, Termote rate-limits logins by the **last**
entry of `X-Forwarded-For`, which is the one your proxy adds. Two proxy
behaviors are safe:

- **Set** the header to the client's address, dropping any value the client
  sent. Caddy and Traefik do this by default, as long as you have not
  configured trusted proxies (Caddy's `trusted_proxies`, Traefik's
  `forwardedHeaders.trustedIPs` or `insecure`). In nginx:
  `proxy_set_header X-Forwarded-For $remote_addr;`.
- **Append** the client's address to whatever the client sent (nginx:
  `proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;`). The real
  address ends up last, so a spoofed value sent by the client is ignored.

The only unsafe setup is a proxy that forwards the client's `X-Forwarded-For`
**unchanged**: clients could then choose their own rate-limit bucket and guess
passwords without limit.

**Several proxies in a row.** Termote only reads the last entry, which is the
address of whatever connected to the proxy directly in front of it. If that
proxy sits behind another one (a load balancer or CDN) and you turn on
trusted proxies so it keeps the upstream header, it appends the *upstream
proxy's* address, not the client's. Logins are still not spoofable, but every
client then shares one rate-limit bucket, so a few failed attempts lock
everyone out for a while. To avoid that, have the proxy in front of Termote
replace the header with the client address it resolved (Caddy:
`header_up X-Forwarded-For {client_ip}`; nginx with the `realip` module:
`proxy_set_header X-Forwarded-For $remote_addr;`).

### nginx example

```nginx
map $http_upgrade $connection_upgrade {
    default upgrade;
    ''      close;
}

server {
    listen 80;
    server_name termote.example.com;
    return 301 https://$host$request_uri;
}

server {
    listen 443 ssl;
    http2 on;
    server_name termote.example.com;

    ssl_certificate     /etc/letsencrypt/live/termote.example.com/fullchain.pem;
    ssl_certificate_key /etc/letsencrypt/live/termote.example.com/privkey.pem;

    add_header Strict-Transport-Security "max-age=31536000" always;
    add_header Cross-Origin-Opener-Policy "same-origin" always;
    add_header Cross-Origin-Embedder-Policy "require-corp" always;

    location / {
        proxy_pass http://127.0.0.1:8080;
        proxy_http_version 1.1;

        proxy_set_header Host $host;
        proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto $scheme;

        # WebSocket (terminal)
        proxy_set_header Upgrade $http_upgrade;
        proxy_set_header Connection $connection_upgrade;
        proxy_read_timeout 1h;
        proxy_send_timeout 1h;
    }
}
```

## Security

Read this section before exposing Termote to the internet.

### The Docker socket is root on the host

Termote creates and manages containers through `/var/run/docker.sock`, mounted
into the `termote` service. Access to the Docker socket is equivalent to root
on the host: anyone who controls Docker can run a privileged container, mount
`/` and change anything on the machine. This is inherent to what Termote does,
and it means:

- Whoever logs in to Termote can take over the host.
- A vulnerability in Termote, or in anything that can reach the `termote`
  service, can take over the host.

Install Termote only on a server you are willing to trust it with, ideally
one dedicated to it, and keep the server and Docker up to date.

### Use strong credentials

- Set a long random `TERMOTE_PASSWORD`, for example
  `openssl rand -base64 24`. Do not reuse a password from elsewhere.
- Keep `.env` readable only by you: `chmod 600 .env`.
- Login attempts are rate limited per client IP (a burst of 5, then one every
  12 seconds). This slows guessing down; it does not make a weak password
  safe.
- Sessions live in server memory. To log every session out, for example after
  changing the password, restart the service:
  `docker compose restart termote`.

### Always use HTTPS

The session cookie is `HttpOnly`, `Secure` and `SameSite=Strict`, so browsers
only send it over HTTPS. Never serve Termote over plain HTTP, and never set
`TERMOTE_COOKIE_INSECURE=true` outside local development: your password,
session cookie and everything typed in a terminal would cross the network in
clear text.

### Never expose the termote service directly

The `termote` service publishes no ports on purpose: only the reverse proxy
can reach it. Do not add a `ports:` mapping that listens on a public interface,
and do not put it on a network other untrusted services can reach. Exposing
it directly bypasses HTTPS and lets clients forge `X-Forwarded-For` to get
around the login rate limit.

### Containers are not virtual machines

Containers created by Termote:

- run `sleep infinity` under an init process and stay up until you pause or
  delete them;
- get the default CPU and memory limits from `.env`, if set;
- join the `termote-workloads` network, which keeps them away from the
  `termote` service and Caddy, but still gives them internet access;
- share the host's kernel, like any Docker container.

Do not run untrusted code in them as if they were a sandbox.

## Operations

- **Logs:** `docker compose logs -f termote` (JSON lines) and
  `docker compose logs -f caddy`.
- **Health check:** `GET /api/health` answers without a login.
- **Update:** `git pull && docker compose up -d --build`.
- **Stop:** `docker compose down`. Containers created by Termote are not part
  of the compose project and keep running; pause or delete them from the web
  portal first if you want them stopped. They carry the label
  `termote.managed=true`, so `docker ps -a --filter label=termote.managed=true`
  lists them.

## Troubleshooting

- **The `termote` service keeps restarting.** Run
  `docker compose logs termote`. An `invalid configuration` message lists every
  bad variable in `.env`.
- **Caddy cannot get a certificate.** Check that `TERMOTE_DOMAIN` resolves to
  the server's public IP and that ports 80 and 443 are open in any firewall.
- **Login succeeds but you are sent back to the login page.** The page is
  served over plain HTTP, so the browser drops the `Secure` cookie. Use HTTPS.
- **The terminal does not connect.** Your proxy is not forwarding WebSocket
  upgrades, or it rewrites the `Host` header. See
  [Running without Caddy](#running-without-caddy).
- **Terminals disconnect after a minute of inactivity.** Your proxy's idle
  timeout is too short; raise it above 30 seconds (nginx:
  `proxy_read_timeout`).
