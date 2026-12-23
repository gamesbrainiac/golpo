#!/bin/sh
# Builds the dev image with podman. The Containerfile reads tools/versions.env itself, so this is
# the same as `podman build --format docker -t golpo-dev .` plus a podman check and the inputs-hash
# label that ensure-image.sh uses to decide whether the image is stale. Runs from the repo root.
# --format docker is REQUIRED: podman's default OCI image format does not support the Containerfile's
# SHELL instruction ("SHELL is not supported for OCI image format ... will be ignored"), which would
# silently run every RUN under plain /bin/sh without -e, -u and pipefail. Always build through this
# script (containerfile_test.sh asserts both the flag and the SHELL line).
# Usage: tools/container/build.sh [extra podman build args]
set -eu
root=$(cd "$(dirname "$0")/../.." && pwd)
command -v podman >/dev/null 2>&1 || { echo "build.sh: podman is not installed" >&2; exit 1; }
cd "$root"
hash=$(sh tools/container/inputs-hash.sh)
exec podman build --format docker -t golpo-dev -f Containerfile --label "dev.golpo.inputs-hash=$hash" "$@" .
