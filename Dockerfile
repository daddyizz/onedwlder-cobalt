# OneDwlder cobalt image + YouTube session (PO-token) server in ONE container.
#
# Base: official cobalt 11.7.1 + Threads overlay (same as ./Dockerfile),
# plus imputnet/yt-session-generator running beside cobalt so cobalt can
# fetch a poToken + visitor_data generated from this container's own IP.
# Both projects are AGPL-3.0.
#   cobalt:               https://github.com/imputnet/cobalt
#   yt-session-generator: https://github.com/imputnet/yt-session-generator
#
# Why not COPY from ghcr.io/imputnet/yt-session-generator:webserver?
# That image is python:3.12-alpine3.19 with its own /usr/local python;
# cobalt is node:24-alpine (newer Alpine/musl, no python at all).
# Copying site-packages across python/musl versions is fragile, so this
# installs python3 + chromium from Alpine repos and the generator's
# pinned requirements instead, mirroring the upstream Dockerfile's
# package list.
#
# Compatibility patch that matters: cobalt 11.7.1 does
# POST {YOUTUBE_SESSION_SERVER}/get_pot (api/src/processing/helpers/
# youtube-session.js forces pathname "/get_pot"), while the generator
# only serves GET /token. The JSON fields already match (potoken,
# visitor_data, updated), so we add a /get_pot route alias in
# server.py at build time. The WSGI app routes on PATH_INFO only and
# ignores the HTTP method, so cobalt's POST works against it.

# ---- stage 1: fetch yt-session-generator source at a pinned commit ----
FROM alpine:3.22 AS session-src
RUN apk add --no-cache git \
    && git clone https://github.com/imputnet/yt-session-generator.git /yt-session-generator \
    && cd /yt-session-generator \
    && git checkout 8cf81999d924e44da95dd6af996c9ac8598f8c9c

# ---- stage 2: cobalt + threads overlay + session server ----
FROM ghcr.io/imputnet/cobalt:11

USER root

# Same apk list as upstream yt-session-generator Dockerfile, minus
# chromium-chromedriver (nodriver talks CDP directly, no chromedriver)
# and freetype-dev (build-only). python3/py3-pip are the runtime.
RUN apk add --no-cache \
      python3 \
      py3-pip \
      xvfb \
      nss \
      freetype \
      harfbuzz \
      ca-certificates \
      ttf-freefont \
      chromium

COPY --from=session-src /yt-session-generator/potoken-generator.py \
                       /yt-session-generator/requirements.txt \
                       /opt/yt-session/
COPY --from=session-src /yt-session-generator/potoken_generator/ \
                       /opt/yt-session/potoken_generator/

# Install pinned deps (nodriver==0.32, undetected-chromedriver==3.5.5,
# websockets==13.1), then apply three patches:
#  1. upstream's own nodriver timing tweak (sleep 0.5 -> 2), globbed
#     because Alpine's python minor version moves over time;
#  2. extractor: sandbox=False + --disable-dev-shm-usage/--disable-gpu.
#     Upstream runs as root, where nodriver auto-adds --no-sandbox;
#     cobalt's image runs as USER node, where Chromium's sandbox
#     normally cannot start inside a container, so opt out explicitly.
#     /dev/shm in containers is tiny (often 64MB), hence the flag.
#  3. server: /get_pot route alias for cobalt (see header comment).
# Each sed is followed by a grep so the build FAILS LOUDLY if upstream
# source drifted and a patch silently did not apply.
RUN pip install --no-cache-dir --break-system-packages \
        -r /opt/yt-session/requirements.txt \
    && sed -i 's/await self.sleep(0.5)/await self.sleep(2)/' \
        /usr/lib/python3.*/site-packages/nodriver/core/browser.py \
    && grep -q 'await self.sleep(2)' \
        /usr/lib/python3.*/site-packages/nodriver/core/browser.py \
    && sed -i 's/nodriver.start(headless=False,/nodriver.start(headless=False, sandbox=False, browser_args=["--disable-dev-shm-usage", "--disable-gpu"],/' \
        /opt/yt-session/potoken_generator/extractor.py \
    && grep -q 'sandbox=False' /opt/yt-session/potoken_generator/extractor.py \
    && sed -i "s|'/token': self.get_potoken,|'/token': self.get_potoken, '/get_pot': self.get_potoken,|" \
        /opt/yt-session/potoken_generator/server.py \
    && grep -q "'/get_pot': self.get_potoken" /opt/yt-session/potoken_generator/server.py \
    && chown -R node:node /opt/yt-session

# Threads overlay, same as ./Dockerfile
COPY --chown=node:node overlay/app/ /app/

COPY entrypoint-session.sh /usr/local/bin/entrypoint-session.sh
RUN chmod +x /usr/local/bin/entrypoint-session.sh

# Cobalt appends /get_pot itself, so this is just the base URL.
# Baked in so Altare needs no env change, but setting the same var in
# Altare's env panel overrides it harmlessly. 127.0.0.1 only: the
# token endpoint must never be reachable from outside the container.
ENV YOUTUBE_SESSION_SERVER=http://127.0.0.1:8080

USER node
WORKDIR /app
EXPOSE 9000
CMD ["/usr/local/bin/entrypoint-session.sh"]
