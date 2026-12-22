#!/bin/sh
# Builds the dev image with podman. The Containerfile reads tools/versions.env itself, so this is
# the same as `podman build -t golpo-dev .`; it only adds a podman check and runs from the repo root.
# Usage: tools/container/build.sh [extra podman build args]
set -eu
root=$(cd "$(dirname "$0")/../.." && pwd)
command -v podman >/dev/null 2>&1 || { echo "build.sh: podman is not installed" >&2; exit 1; }
cd "$root"
exec podman build -t golpo-dev -f Containerfile "$@" .
