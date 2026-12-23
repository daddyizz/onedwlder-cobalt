# OneDwlder cobalt image + bgutil PO-token server in ONE container.
#
# Base: official cobalt 11.7.1 + Threads overlay (same as
# ./Dockerfile.plain), plus Brainicism/bgutil-ytdlp-pot-provider
# running beside cobalt so cobalt can fetch a poToken +
# visitor_data minted from this container's own IP.
#   cobalt:  https://github.com/imputnet/cobalt (AGPL-3.0)
#   bgutil:  https://github.com/Brainicism/bgutil-ytdlp-pot-provider
#            (GPL-3.0-only)
#
# Replaces the yt-session-generator image (./Dockerfile.session):
# that generator drives a headed Chromium and its extractor timed
# out on every token attempt from Altare (Dec 2026), so YouTube
# stayed blocked. bgutil mints BotGuard tokens in pure Node - no
# Chromium/Python/Xvfb - and cobalt 11.7.1 already accepts its
# response shape (validateSession maps contentBinding ->
# visitor_data, poToken -> potoken). A tiny caching shim
# (pot-shim.js) sits in front so cobalt's 300s reloads do not
# trigger a ~15-30s token generation each time.
#
# canvas is dropped from bgutil's dependencies: neither the server
# source nor bgutils-js imports it, and its native prebuilds are
# glibc-only, which would break the install on Alpine/musl.

# ---- stage 1: build bgutil server at a pinned commit ----
FROM node:24-alpine AS bgutil-build
RUN apk add --no-cache git \
    && git clone https://github.com/Brainicism/bgutil-ytdlp-pot-provider.git /bgutil \
    && cd /bgutil \
    && git checkout 26475e9d3665b972c4aeb83b4dbaafcf64b88438
WORKDIR /bgutil/server
RUN npm pkg delete dependencies.canvas \
    && npm install --no-audit --no-fund \
    && npx tsc \
    && npm prune --omit=dev --no-audit --no-fund

# ---- stage 2: cobalt + threads overlay + bgutil + shim ----
FROM ghcr.io/imputnet/cobalt:11

USER root

COPY --from=bgutil-build --chown=node:node /bgutil/server/build /opt/bgutil-pot/build
COPY --from=bgutil-build --chown=node:node /bgutil/server/node_modules /opt/bgutil-pot/node_modules
COPY --from=bgutil-build --chown=node:node /bgutil/server/package.json /opt/bgutil-pot/package.json
COPY --chown=node:node pot-shim.js /opt/bgutil-pot/pot-shim.js

# Threads overlay, same as ./Dockerfile.plain
COPY --chown=node:node overlay/app/ /app/

COPY entrypoint-bgutil.sh /usr/local/bin/entrypoint-bgutil.sh
RUN chmod +x /usr/local/bin/entrypoint-bgutil.sh

# Cobalt appends /get_pot itself, so this is just the base URL of
# the caching shim. Baked in so Altare needs no env change.
# 127.0.0.1 only: the token endpoint must never be reachable from
# outside the container.
ENV YOUTUBE_SESSION_SERVER=http://127.0.0.1:8080
# bgutil mints web/mweb BotGuard tokens; MWEB is the client
# yt-dlp+bgutil is proven with. Cobalt default WEB_EMBEDDED
# returned video.unavailable for token-blocked videos.
ENV YOUTUBE_SESSION_INNERTUBE_CLIENT=ANDROID_VR

USER node
WORKDIR /app
EXPOSE 9000
CMD ["/usr/local/bin/entrypoint-bgutil.sh"]
