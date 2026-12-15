#!/bin/sh
# OneDwlder entrypoint: YouTube session (PO-token) server + cobalt API
# in one container. Cobalt is the main process (exec, so it receives
# signals and its exit stops the container); the session server runs
# beside it on 127.0.0.1:8080 and is restarted if it dies.
#
# The generator needs a headed Chromium (headless=False upstream),
# so Xvfb provides the display, same as upstream's startup-webserver.sh.

set -u

export DISPLAY=:99
XVFB_WHD=${XVFB_WHD:-1280x720x16}

echo "[entrypoint] starting Xvfb on $DISPLAY ($XVFB_WHD)"
Xvfb :99 -ac -screen 0 "$XVFB_WHD" -nolisten tcp >/dev/null 2>&1 &
sleep 2

# Session server supervisor loop. Bind stays at the generator's
# default 127.0.0.1 (do NOT pass --bind 0.0.0.0: the token endpoint
# must not be reachable from outside the container; cobalt is local).
# Token is generated on startup and refreshed every 300s by default;
# cobalt reloads it every 300s too, so a slow first generation only
# delays PO-token use by a few minutes, cobalt itself starts now.
(
    while true; do
        echo "[entrypoint] starting yt-session-generator on 127.0.0.1:8080"
        cd /opt/yt-session && python3 potoken-generator.py --port 8080
        echo "[entrypoint] yt-session-generator exited ($?), restarting in 10s"
        sleep 10
    done
) &

echo "[entrypoint] starting cobalt on port 9000"
cd /app
exec node src/cobalt
