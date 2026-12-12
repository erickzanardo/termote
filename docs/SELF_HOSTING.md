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
| `TERMOTE_CONTAINER_MEMORY` | no limit, or `TERMOTE_CONTAINER_MEMORY_MAX` when that is set | Default memory limit for new containers, as a Docker-style size: `512m`, `1g`, or a number of bytes. Minimum `6m`. Leave empty for no limit. Users can pick another limit when creating a container, and change it later. |
| `TERMOTE_CONTAINER_MEMORY_MAX` | no maximum | Largest memory limit users may pick, in the same format. Minimum `6m`, and at least `TERMOTE_CONTAINER_MEMORY`. When set, users cannot create a container without a memory limit. |
| `TERMOTE_CONTAINER_CPUS` | no limit | CPU limit applied to new containers, as a decimal number of CPUs such as `0.5` or `2`. Minimum `0.01`. Leave empty for no limit. |

Default limits apply to containers created after the change; existing
containers keep their limits. A container's memory limit can be changed from
its card in the web app, without losing its files: a running container gets
the new limit right away, a stopped one when it starts.

Memory limits come without swap: a container that reaches its limit cannot
spill into swap. Lowering a limit below what a container uses makes the kernel
reclaim memory, and kill processes when it cannot; the web app warns before
lowering a limit.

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
Caddy), you can use it instead of the bundled Caddy. For Caddy, follow
[Using an existing Caddy](#using-an-existing-caddy); for other
proxies, the steps below and the [nginx example](#nginx-example) apply.

1. Set `COMPOSE_PROFILES=` (empty) in `.env` so the `caddy` service is
   skipped. `TERMOTE_DOMAIN` is then unused. Edit the existing
   `COMPOSE_PROFILES=caddy` line rather than adding a new one: if the variable
   appears twice, the last one wins. Check that only `termote` is left:

   ```sh
   docker compose config --services
   ```

   If `caddy` is still listed, look for another `COMPOSE_PROFILES` line in
   `.env` (`grep COMPOSE_PROFILES .env`) and for a `COMPOSE_PROFILES`
   variable exported in your shell, which takes precedence over `.env`.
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
5. Allow slow responses. Cloning a big container can take several minutes
   before the server answers; give API requests a response timeout of at
   least 30 minutes.
6. Forward the `Host` header unchanged. The server checks the WebSocket's
   `Origin` against the host the browser used, so a rewritten `Host` makes
   terminals fail to connect.
7. Set `X-Forwarded-For` safely (see below).
8. Optionally send the same response headers as the bundled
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

### Using an existing Caddy

If Caddy already serves other sites on the server, add Termote to it instead
of running the bundled one, which would fail to start because ports 80 and 443
are taken. Caddy handles HTTPS, the HTTP redirect, WebSocket upgrades, the
`Host` header and `X-Forwarded-For` correctly by default, so you only add a
site block.

**Before you start:**

- Set `COMPOSE_PROFILES=` (empty) in `.env` and check it with
  `docker compose config --services`, as described in
  [Running without Caddy](#running-without-caddy).
- Use a dedicated subdomain, such as `termote.example.com`. Termote must be
  served at the root of its host: sub-paths like `example.com/termote` are not
  supported.
- Create the DNS records first and wait until they resolve, so Caddy can get a
  certificate on its first try:
  - an `A` record pointing at the server's public IPv4 address;
  - an `AAAA` record **only** if the server has a public IPv6 address that
    Caddy answers on. A wrong `AAAA` record breaks certificate issuance,
    because Let's Encrypt prefers IPv6 when one exists.

  ```sh
  dig +short A termote.example.com     # the server's IPv4 address
  dig +short AAAA termote.example.com  # empty, or the server's IPv6 address
  ```

Then follow the steps for where your Caddy runs.

#### Caddy installed on the host

1. Publish Termote on loopback only, with a `docker-compose.override.yml` next
   to `docker-compose.yml`. Pick a port that is free on the host; this example
   uses `8080`:

   ```yaml
   services:
     termote:
       ports:
         - "127.0.0.1:8080:8080"
   ```

   Never publish it as `8080:8080`, which listens on every interface. Apply it
   with `docker compose up -d`.

2. Add a site block to your Caddyfile (usually `/etc/caddy/Caddyfile`), using
   the same port. The `header` block matches the bundled
   [`Caddyfile`](../Caddyfile):

   ```caddyfile
   termote.example.com {
   	encode zstd gzip

   	header {
   		# Cross-origin isolation lets Flutter's Skwasm renderer run multi-threaded.
   		Cross-Origin-Opener-Policy "same-origin"
   		Cross-Origin-Embedder-Policy "require-corp"
   		Strict-Transport-Security "max-age=31536000"
   		X-Content-Type-Options "nosniff"
   		Referrer-Policy "same-origin"
   		-Server
   	}

   	# Flush immediately so terminal output is not buffered.
   	reverse_proxy 127.0.0.1:8080 {
   		flush_interval -1
   	}
   }
   ```

3. Validate the configuration, and reload Caddy only if it is valid, so a
   typo does not take your other sites down:

   ```sh
   caddy validate --config /etc/caddy/Caddyfile
   sudo systemctl reload caddy
   ```

#### Caddy running in Docker

Your Caddy container reaches Termote over the `termote-proxy` network, so
nothing is published on the host.

1. Start Termote first (`docker compose up -d`), which creates the
   `termote-proxy` network.

2. Attach your Caddy service to that network as an external network, in the
   compose file that runs it:

   ```yaml
   services:
     caddy:
       # ...
       networks:
         - default        # keep the networks Caddy already uses
         - termote-proxy

   networks:
     termote-proxy:
       external: true
   ```

   If the service had no `networks:` key before, it was only on `default`;
   list `default` explicitly as above, or it loses access to your other
   services. Recreate it with `docker compose up -d caddy`.

3. Add the same site block as for a host install, but proxy to the `termote`
   service by name:

   ```caddyfile
   termote.example.com {
   	# encode and header blocks as above

   	reverse_proxy termote:8080 {
   		flush_interval -1
   	}
   }
   ```

4. Validate and reload from inside the container (adjust the path if your
   Caddyfile is mounted elsewhere):

   ```sh
   docker compose exec caddy caddy validate --config /etc/caddy/Caddyfile
   docker compose exec caddy caddy reload --config /etc/caddy/Caddyfile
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
- get the default CPU and memory limits from `.env`, if set, or the memory
  limit picked when creating them;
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
- **Disk usage of clones:** cloning a container saves a copy of its files as
  a Docker image (`termote-clone/<name>:<timestamp>`), so each clone takes
  about as much disk space as the files its source added to its image.
  Deleting a clone from the portal also deletes its image once no other
  container uses it. `docker images 'termote-clone/*'` lists them. With
  Docker's classic image store, deleting a clone that was itself cloned only
  untags its image, which stays as a dangling `<none>` image that this
  command does not list: run `docker image prune` once the later clone is
  deleted too.

## Troubleshooting

- **The `termote` service keeps restarting.** Run
  `docker compose logs termote`. An `invalid configuration` message lists every
  bad variable in `.env`.
- **Caddy cannot get a certificate.** Check that `TERMOTE_DOMAIN` resolves to
  the server's public IP and that ports 80 and 443 are open in any firewall.
  If the domain has an `AAAA` record, it must point at this server's IPv6
  address; otherwise remove it (`dig +short AAAA <domain>`).
- **`failed to bind host port 0.0.0.0:80/tcp: address already in use`.** The
  bundled Caddy started while another proxy already uses ports 80 and 443. If
  you meant to use your own proxy, `COMPOSE_PROFILES` still contains `caddy`,
  usually because a second `COMPOSE_PROFILES=caddy` line further down in
  `.env` overrides the empty one (the last line wins). Keep a single
  `COMPOSE_PROFILES=` line, check that `docker compose config --services`
  lists only `termote`, and remove the failed container with
  `docker compose --profile caddy rm -f caddy`. See
  [Running without Caddy](#running-without-caddy).
- **Login succeeds but you are sent back to the login page.** The page is
  served over plain HTTP, so the browser drops the `Secure` cookie. Use HTTPS.
- **The terminal does not connect.** Your proxy is not forwarding WebSocket
  upgrades, or it rewrites the `Host` header. See
  [Running without Caddy](#running-without-caddy).
- **Terminals disconnect after a minute of inactivity.** Your proxy's idle
  timeout is too short; raise it above 30 seconds (nginx:
  `proxy_read_timeout`).
