#!/bin/sh
# `make container-build`: builds golpo-dev with podman when it is missing or when the Containerfile,
# tools/versions.env or tools/container/* changed since it was built (image label
# dev.golpo.inputs-hash). Never starts, creates or changes the podman machine.
# GOLPO_CONTAINER_NO_BUILD=1: a missing or stale image is an error, never a build (used by tests).
# Usage: tools/container/ensure-image.sh
set -eu
root=$(cd "$(dirname "$0")/../.." && pwd)
command -v podman >/dev/null 2>&1 || { echo "container: podman is not installed (this repository uses podman only)" >&2; exit 1; }
if ! podman info >/dev/null 2>&1; then
  echo "container: podman cannot reach its engine. On macOS or Windows start the machine yourself (podman machine start); this script never starts or changes it." >&2
  exit 1
fi
want=$(sh "$root/tools/container/inputs-hash.sh")
have=$(podman image inspect golpo-dev --format '{{ index .Labels "dev.golpo.inputs-hash" }}' 2>/dev/null || true)
if [ "$have" = "$want" ]; then
  echo "container: image golpo-dev is current ($want)"
  exit 0
fi
if [ "${GOLPO_CONTAINER_NO_BUILD:-}" = 1 ]; then
  echo "container: image golpo-dev is missing or out of date and GOLPO_CONTAINER_NO_BUILD=1 forbids building; run make container-build" >&2
  exit 1
fi
if [ -z "$have" ] || [ "$have" = "<no value>" ]; then echo "container: building golpo-dev (missing or unlabelled)"; else echo "container: rebuilding golpo-dev (inputs changed)"; fi
exec sh "$root/tools/container/build.sh"
