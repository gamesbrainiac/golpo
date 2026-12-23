#!/bin/sh
# Runs a command inside the golpo-dev container against a copy of the working tree.
# Usage: tools/container/run.sh <command> [args...]      e.g. run.sh make check
#   GOLPO_CONTAINER_TIMEOUT=5400   hard limit in seconds for the whole run (optional).
#   GOLPO_CONTAINER_EXPORT="app/build/app/outputs/flutter-apk"  paths (relative, space separated)
#       copied out to build/container-out/ on the host after the command.
# Design (docs/dev-container.md): the host tree is mounted READ-ONLY at /src; entry.sh copies the
# sources (never .git, .env*, .dart_tool, node_modules, build outputs) into the named volume
# golpo-work-<hash of this path> mounted at /work, so host-built artefacts are never reused in the
# container and the container can never change the host tree. Caches live in named volumes.
set -eu
root=$(cd "$(dirname "$0")/../.." && pwd)
[ $# -ge 1 ] || { echo "usage: run.sh <command> [args...]" >&2; exit 2; }
sh "$root/tools/container/ensure-image.sh" >&2

if command -v sha256sum >/dev/null 2>&1; then h=$(printf '%s' "$root" | sha256sum); else h=$(printf '%s' "$root" | shasum -a 256); fi
work="golpo-work-$(printf '%s' "$h" | cut -c1-12)"

tty=""; if [ -t 0 ] && [ -t 1 ]; then tty="-it"; fi

# Explicit allowlist of environment variables passed through (only when set on the host).
envargs=""
for v in GOLPO_CHECK_STEPS ARGS PLUGINS GOLPO_GRADLE_JVMARGS; do
  eval "set_=\${$v+x}"
  [ -z "$set_" ] || envargs="$envargs -e $v"
done

export_mount=""; export_env=""
if [ -n "${GOLPO_CONTAINER_EXPORT:-}" ]; then
  mkdir -p "$root/build/container-out"
  export_mount="-v $root/build/container-out:/out:Z"
  export_env="-e GOLPO_CONTAINER_EXPORT"
fi

# GOLPO_CONTAINER_SDK_VOLUME=1 (Android builds): named volumes, copied from the image on first use and
# owned by the container user, over the Android SDK (Gradle installs SDK packages there) and over
# Flutter's Gradle plugin build (flutter_tools/gradle, an included build that Gradle writes into);
# neither is writable under --read-only otherwise.
sdk_mount=""
[ -z "${GOLPO_CONTAINER_SDK_VOLUME:-}" ] || sdk_mount="-v golpo-android-sdk:/opt/android-sdk -v golpo-flutter-packages:/opt/flutter/packages"

# Optional hard limit in seconds (host env GOLPO_CONTAINER_TIMEOUT): podman kills the container.
limit=""; [ -z "${GOLPO_CONTAINER_TIMEOUT:-}" ] || limit="--timeout $GOLPO_CONTAINER_TIMEOUT"

# shellcheck disable=SC2086 # the option lists above are intentionally word-split
exec podman run --rm $tty $limit \
  --userns=keep-id:uid=1000,gid=1000 \
  --cap-drop=all --security-opt=no-new-privileges \
  --read-only \
  -e GOLPO_IN_CONTAINER=1 $envargs $export_env \
  -v "$root":/src:ro,Z \
  -v "$work":/work \
  -v "$work-tmp":/tmp \
  -v golpo-home:/home/golpo \
  -v golpo-flutter-cache:/opt/flutter/bin/cache \
  $export_mount $sdk_mount \
  -w /work \
  golpo-dev bash /src/tools/container/entry.sh "$@"
