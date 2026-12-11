# syntax=docker/dockerfile:1

# Termote: one image containing the Go server and the Flutter web build.
#
#   1. web    – builds the Flutter web app (platform independent output)
#   2. server – builds a static Go binary for the target platform
#   3. final  – distroless runtime with just the binary and the web build

ARG FLUTTER_VERSION=3.50.2
ARG GO_VERSION=1.27

# ---------------------------------------------------------------------------
# 1. Flutter web build
# ---------------------------------------------------------------------------
# The web build is architecture independent, so always build it natively.
FROM --platform=$BUILDPLATFORM debian:bookworm-slim AS web
ARG FLUTTER_VERSION

RUN apt-get update \
 && apt-get install -y --no-install-recommends ca-certificates curl git unzip xz-utils \
 && rm -rf /var/lib/apt/lists/*

RUN git clone --depth 1 --branch "${FLUTTER_VERSION}" https://github.com/flutter/flutter.git /opt/flutter
ENV PATH="/opt/flutter/bin:${PATH}" \
    FLUTTER_SUPPRESS_ANALYTICS=true \
    PUB_CACHE=/root/.pub-cache
RUN git config --global --add safe.directory /opt/flutter \
 && flutter config --no-analytics --no-cli-animations \
 && flutter precache --web

WORKDIR /src/web
# Resolve dependencies first so they are cached across source changes.
COPY web/pubspec.yaml web/pubspec.lock ./
COPY web/packages ./packages
RUN --mount=type=cache,target=/root/.pub-cache flutter pub get

COPY web/ ./
# --no-web-resources-cdn: ship CanvasKit/Skwasm with the build instead of
# loading them from Google's CDN at runtime (self-hosted installs).
RUN --mount=type=cache,target=/root/.pub-cache \
    flutter build web --release --no-web-resources-cdn -t lib/main_production.dart

# ---------------------------------------------------------------------------
# 2. Go server build
# ---------------------------------------------------------------------------
FROM --platform=$BUILDPLATFORM golang:${GO_VERSION}-alpine AS server
ARG TARGETOS
ARG TARGETARCH

WORKDIR /src/server
COPY server/go.mod ./
COPY server/go.su[m] ./
RUN --mount=type=cache,target=/go/pkg/mod go mod download

COPY server/ ./
RUN --mount=type=cache,target=/go/pkg/mod \
    --mount=type=cache,target=/root/.cache/go-build \
    CGO_ENABLED=0 GOOS=$TARGETOS GOARCH=$TARGETARCH \
    go build -trimpath -ldflags="-s -w" -o /out/termote ./cmd/termote

# ---------------------------------------------------------------------------
# 3. Runtime
# ---------------------------------------------------------------------------
# Runs as root on purpose: the process needs the host's Docker socket, whose
# group id differs between hosts, and socket access is root-equivalent anyway.
FROM gcr.io/distroless/static-debian12 AS final

COPY --from=server /out/termote /usr/local/bin/termote
COPY --from=web /src/web/build/web /srv/termote/web

ENV TERMOTE_LISTEN_ADDR=:8080 \
    TERMOTE_STATIC_DIR=/srv/termote/web
EXPOSE 8080

ENTRYPOINT ["/usr/local/bin/termote"]
