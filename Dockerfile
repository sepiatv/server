FROM --platform=$BUILDPLATFORM golang:1.27-alpine AS build
ARG TARGETOS TARGETARCH
WORKDIR /src
COPY go.mod go.sum ./
RUN go mod download
COPY . .
# The version /v1/info and the root page show: the release tag without "v", or main-<sha>.
ARG VERSION=dev
RUN CGO_ENABLED=0 GOOS=$TARGETOS GOARCH=$TARGETARCH go build -trimpath -ldflags="-s -w -X main.version=$VERSION" -o /sepia-server .

FROM alpine:3.22
ARG TARGETARCH
# yt-dlp: trailers played on TVs (/v1/videos/{key}/stream). The zipapp on
# python3, not the one-file build: that one unpacks ~80 MB to /tmp on every run
# (an SD card here). The server copies it to /tmp and lets it update itself
# daily: YouTube breaks old releases.
ARG YTDLP_VERSION=2026.10.26
RUN apk add --no-cache ffmpeg ca-certificates tzdata python3 \
 && adduser -D -u 1000 sepia \
 && base=https://github.com/yt-dlp/yt-dlp/releases/download/$YTDLP_VERSION \
 && wget -q -O /tmp/SUMS $base/SHA2-256SUMS \
 && wget -q -O /usr/local/bin/yt-dlp $base/yt-dlp \
 && echo "$(grep ' yt-dlp$' /tmp/SUMS | cut -d' ' -f1)  /usr/local/bin/yt-dlp" | sha256sum -c - \
 && chmod 755 /usr/local/bin/yt-dlp \
 && rm /tmp/SUMS
# PO tokens: YouTube answers "Sign in to confirm you're not a bot" to a home IP
# without one. bgutil-ytdlp-pot-provider is a yt-dlp plugin that asks a bgutil
# server for the token (http://127.0.0.1:4416 by default: a sidecar container in the
# same pod, brainicism/bgutil-ytdlp-pot-provider). The versions must be the same.
# /etc/yt-dlp/plugins/ is one of yt-dlp's plugin dirs; the zip is read in place by the
# program and by the worker's import (YoutubeDL() loads plugins from the default dirs).
ARG BGUTIL_VERSION=2.0.2
ARG BGUTIL_SHA256=a26b980bf6d8e8400d8f21445daa4d8381bf6183d20f0be309391f86b31e27ef
RUN install -d /etc/yt-dlp/plugins \
 && wget -q -O /etc/yt-dlp/plugins/bgutil-ytdlp-pot-provider.zip \
    https://github.com/Brainicism/bgutil-ytdlp-pot-provider/releases/download/$BGUTIL_VERSION/bgutil-ytdlp-pot-provider.zip \
 && echo "$BGUTIL_SHA256  /etc/yt-dlp/plugins/bgutil-ytdlp-pot-provider.zip" | sha256sum -c - \
 && chmod 644 /etc/yt-dlp/plugins/bgutil-ytdlp-pot-provider.zip
# The database's dir belongs to sepia (uid 1000, as before the rename): a fresh Docker
# volume on /data takes the image dir's owner, and a root-owned one can't take
# /data/sepia-server.db.
RUN install -d -o sepia -g sepia /data
COPY --from=build /sepia-server /usr/local/bin/sepia-server
USER 1000
ENTRYPOINT ["/usr/local/bin/sepia-server"]
