# Source
FROM busybox:1-uclibc AS source
# busybox ash: fail the RUN when any command in a pipe fails, not just the last.
SHELL ["/bin/ash", "-o", "pipefail", "-c"]

RUN mkdir /tmp/src
RUN wget -qO- https://github.com/YouROK/TorrServer/archive/refs/tags/MatriX.152.tar.gz | tar --strip-components=1 -xzv -C /tmp/src

# Frontend
# Node 16, as upstream's own Dockerfile: the web UI builds with react-scripts 4
# (webpack 4), which needs it. Build stage only; it ships nothing at runtime.
FROM node:16-alpine AS front

COPY --from=source /tmp/src/web /tmp/src

WORKDIR /tmp/src/

# --ignore-engines: transitive deps (node-releases >= 2.0.66) now declare
# "node": ">=18" and yarn refuses Node 16 outright. node-releases is a JSON data
# package for browserslist, so the engines field is a declaration, not a real
# requirement; a genuine incompatibility would still fail `yarn run build`.
RUN --mount=type=cache,target=/usr/local/share/.cache/yarn \
  yarn install --ignore-engines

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
