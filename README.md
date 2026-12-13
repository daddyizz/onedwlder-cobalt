# onedwlder-cobalt

Docker image for the OneDwlder video downloader API: the official
[cobalt](https://github.com/imputnet/cobalt) 11.7.1 image
(`ghcr.io/imputnet/cobalt:11`) with Threads support layered on top
(imputnet/cobalt PR #1612, applied as a file overlay under `overlay/app/`).

Built and pushed to `ghcr.io/daddyizz/onedwlder-cobalt` by GitHub Actions
on every push to `main`. Deployed on Altare as the `onedwlder-api` app.

Cobalt is licensed AGPL-3.0. The Threads engine vendored in the overlay
carries its own license file.
