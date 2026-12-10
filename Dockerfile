# Source
FROM busybox:1-uclibc AS source
# busybox ash: fail the RUN when any command in a pipe fails, not just the last.
SHELL ["/bin/ash", "-o", "pipefail", "-c"]

RUN mkdir /tmp/src
RUN wget -qO- https://github.com/YouROK/TorrServer/archive/refs/tags/MatriX.152.tar.gz | tar --strip-components=1 -xzv -C /tmp/src

# Frontend
# Node 20, as upstream's own Dockerfile since MatriX.152: the web UI moved to
# react-scripts 5 + react-app-rewired (webpack 5), and its yarn.lock now pulls
# deps that declare "node": ">=18". Build stage only; it ships nothing at runtime.
FROM node:20-alpine AS front

# Upstream sets this too (legacy OpenSSL hashes for the webpack toolchain); kept so
# the web UI builds the same way upstream builds it.
ENV NODE_OPTIONS=--openssl-legacy-provider

COPY --from=source /tmp/src/web /tmp/src

WORKDIR /tmp/src/

# --frozen-lockfile: build exactly upstream's yarn.lock, and fail if it is out of
# step with package.json rather than quietly resolving newer versions.
RUN --mount=type=cache,target=/usr/local/share/.cache/yarn \
  yarn install --frozen-lockfile

RUN yarn run build

# Server
FROM golang:1.27-alpine@sha256:70bd7ddea8b6cbe5d6943cde279d6b67feb10cc924fb9100d1d8757c1575b280 AS server

COPY --from=source /tmp/src /tmp/src
COPY --from=front /tmp/src/build /tmp/src/web/build

WORKDIR /tmp/src

RUN --mount=type=cache,target=/root/.cache/go-build go run gen_web.go

WORKDIR /tmp/src/server

RUN --mount=type=cache,target=/go/pkg/mod --mount=type=cache,target=/root/.cache/go-build \
  CGO_ENABLED=0 go build -ldflags '-w -s' -tags=nosqlite -trimpath --o "torrserver" ./cmd

# Final
FROM scratch AS compile

COPY --from=server /tmp/src/server/torrserver /torrserver

ENTRYPOINT ["/torrserver"]
