#!/bin/sh
# OneDwlder entrypoint: bgutil PO-token server + caching shim + cobalt
# API in one container. Cobalt is the main process (exec, so it
# receives signals and its exit stops the container); bgutil and the
# shim run beside it on 127.0.0.1 and are restarted if they die.
#
# bgutil (Brainicism/bgutil-ytdlp-pot-provider) mints BotGuard
# PO tokens in pure Node - no Chromium, no Python, no Xvfb, unlike
# the yt-session-generator image this replaces. Cobalt 11.7.1
# accepts bgutil's response shape directly (poToken/contentBinding).

set -u

# bgutil PO-token server, localhost only (default host is 127.0.0.1;
# do NOT pass --host 0.0.0.0: the token endpoint must not be
# reachable from outside the container; cobalt is local).
(
    while true; do
        echo "[entrypoint] starting bgutil pot server on 127.0.0.1:4416"
        cd /opt/bgutil-pot && node build/main.js --port 4416
        echo "[entrypoint] bgutil exited ($?), restarting in 10s"
        sleep 10
    done
) &

# Caching shim cobalt actually talks to (YOUTUBE_SESSION_SERVER).
(
    while true; do
        echo "[entrypoint] starting pot-shim on 127.0.0.1:8080"
        node /opt/bgutil-pot/pot-shim.js
        echo "[entrypoint] pot-shim exited ($?), restarting in 10s"
        sleep 10
    done
) &

echo "[entrypoint] starting cobalt on port 9000"
cd /app
exec node src/cobalt
