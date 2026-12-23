#!/bin/sh
# `make container-build-android`: builds the debug APK in the golpo-dev container and exports it
# to build/container-out/<APK_DEBUG_PATH> on the host (never into the host's app/build).
# Read APK_DEBUG_PATH from tools/versions.env; GOLPO_CONTAINER_TIMEOUT is honoured by run.sh.
# The container build uses the named volume golpo-android-sdk over /opt/android-sdk (writable
# copy of the image's SDK, so Gradle can install packages) and a Gradle heap that fits a 7.45 GiB
# podman machine (GOLPO_GRADLE_JVMARGS, overridable from the host).
set -eu
root=$(cd "$(dirname "$0")/../.." && pwd)
APK_DEBUG_PATH=$(sed -n 's/^APK_DEBUG_PATH=//p' "$root/tools/versions.env")
[ -n "$APK_DEBUG_PATH" ] || { echo "error: APK_DEBUG_PATH missing from tools/versions.env" >&2; exit 1; }
GOLPO_CONTAINER_EXPORT=$APK_DEBUG_PATH
GOLPO_CONTAINER_SDK_VOLUME=1
GOLPO_GRADLE_JVMARGS=${GOLPO_GRADLE_JVMARGS:--Xmx3g -XX:MaxMetaspaceSize=1g -XX:ReservedCodeCacheSize=256m}
export GOLPO_CONTAINER_EXPORT GOLPO_CONTAINER_SDK_VOLUME GOLPO_GRADLE_JVMARGS
exec sh "$root/tools/container/run.sh" make build-android
