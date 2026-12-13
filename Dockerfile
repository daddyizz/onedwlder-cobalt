# OneDwlder cobalt image: official cobalt 11.7.1 + Threads support
# (imputnet/cobalt PR #1612, applied as a file overlay on /app).
# Cobalt is AGPL-3.0; upstream: https://github.com/imputnet/cobalt
FROM ghcr.io/imputnet/cobalt:11

COPY --chown=node:node overlay/app/ /app/
