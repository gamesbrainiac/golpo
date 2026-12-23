#!/bin/sh
# Builds the dev image with podman. The Containerfile reads tools/versions.env itself, so this is
# the same as `podman build -t golpo-dev .` plus a podman check and the inputs-hash label that
# ensure-image.sh uses to decide whether the image is stale. Runs from the repo root.
# Usage: tools/container/build.sh [extra podman build args]
set -eu
root=$(cd "$(dirname "$0")/../.." && pwd)
command -v podman >/dev/null 2>&1 || { echo "build.sh: podman is not installed" >&2; exit 1; }
cd "$root"
hash=$(sh tools/container/inputs-hash.sh)
exec podman build -t golpo-dev -f Containerfile --label "dev.golpo.inputs-hash=$hash" "$@" .
