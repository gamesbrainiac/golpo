#!/bin/sh
# `make container-build-android-<flavour>` (usage: build-android.sh <flavour>): builds the debug APK of
# one build flavour (store or open) in the golpo-dev container with `make build-android-<flavour>` and
# exports it to build/container-out/<APK_DEBUG_PATH_STORE or _OPEN> on the host (never into the host's
# app/build). No flavour, or an unknown one, fails at once (exit 2) with the list of valid flavours.
# Reads the APK paths from tools/versions.env; GOLPO_CONTAINER_TIMEOUT is honoured by run.sh.
# The container build uses the named volume golpo-android-sdk over /opt/android-sdk (writable
# copy of the image's SDK, so Gradle can install packages) and a Gradle heap that fits a 7.45 GiB
# podman machine (GOLPO_GRADLE_JVMARGS, overridable from the host).
set -eu
root=$(cd "$(dirname "$0")/../.." && pwd)
flavour=${1:-}
case $flavour in
  store) key=APK_DEBUG_PATH_STORE ;;
  open) key=APK_DEBUG_PATH_OPEN ;;
  '') echo "error: no build flavour named; valid flavours: store, open (for example: make container-build-android-store or make container-build-android-open)" >&2; exit 2 ;;
  *) echo "error: unknown build flavour \"$flavour\"; valid flavours: store, open (make container-build-android-store or make container-build-android-open)" >&2; exit 2 ;;
esac
APK_PATH=$(sed -n "s/^$key=//p" "$root/tools/versions.env")
[ -n "$APK_PATH" ] || { echo "error: $key missing from tools/versions.env" >&2; exit 1; }
GOLPO_CONTAINER_EXPORT=$APK_PATH
GOLPO_CONTAINER_SDK_VOLUME=1
GOLPO_GRADLE_JVMARGS=${GOLPO_GRADLE_JVMARGS:--Xmx3g -XX:MaxMetaspaceSize=1g -XX:ReservedCodeCacheSize=256m}
export GOLPO_CONTAINER_EXPORT GOLPO_CONTAINER_SDK_VOLUME GOLPO_GRADLE_JVMARGS
exec sh "$root/tools/container/run.sh" make "build-android-$flavour"
