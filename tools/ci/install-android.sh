#!/bin/sh
# Installs the JDK and the pinned Android SDK and NDK for the GitHub Actions job `apk` (.github/actions/toolchain with
# `android: "true"`), after tools/ci/install-toolchain.sh. Every version comes from tools/versions.env and every download goes
# through tools/container/fetch.sh with its SHA-256 in tools/container/checksums.txt. sdkmanager is not used: it checks SHA-1 only.
# The SDK stays owned by root and holds no accepted licence, on purpose: the build runs as `golpo`, so when Gradle needs a part
# that is not pinned here it stops with the name of the part and cannot fetch it unchecked. Then pin that part.
# Run as root from the repository root. Idempotent: skips a part whose directory is already there (restored from the CI cache).
# ANDROID_HOME names the folder (default /opt/android-sdk); GOLPO_RUST_DIR is for the test only.
# Usage: sh tools/ci/install-android.sh
set -eu
root=$(cd "$(dirname "$0")/../.." && pwd)
. "$root/tools/versions.env"
sdk=${ANDROID_HOME:-/opt/android-sdk}
export DEBIAN_FRONTEND=noninteractive

apt-get update
apt-get install -y --no-install-recommends unzip "openjdk-${JDK_VERSION}-jdk-headless"
rm -rf /var/lib/apt/lists/*

arch=$(dpkg --print-architecture)
mkdir -p "$sdk"

# part <row in checksums.txt> <version> <folder in the SDK>: the folder appears only when it is complete.
part() {
  [ ! -d "$sdk/$3" ] || return 0
  work=$(mktemp -d "$sdk/.part.XXXXXX")
  sh "$root/tools/container/fetch.sh" "$1" "$2" "$arch" "$work/part.zip"
  mkdir "$work/tree"
  unzip -q "$work/part.zip" -d "$work/tree"
  # Most archives hold one folder with a name of its own; CMake's holds its files directly.
  from=$work/tree
  [ -f "$from/source.properties" ] || from=$(dirname "$(ls "$work"/tree/*/source.properties)")
  [ -f "$from/source.properties" ] || { echo "ci: $1 $2 has no source.properties: not an Android SDK package" >&2; exit 1; }
  mkdir -p "$(dirname "$sdk/$3")"
  chmod -R go+rX "$from"
  mv "$from" "$sdk/$3"
  rm -rf "$work"
}
part android-platform "$ANDROID_COMPILE_SDK" "platforms/android-$ANDROID_COMPILE_SDK"
part android-platform "$ANDROID_PLUGIN_SDK" "platforms/android-$ANDROID_PLUGIN_SDK"
part android-build-tools "$ANDROID_BUILD_TOOLS" "build-tools/$ANDROID_BUILD_TOOLS"
part android-platform-tools "$ANDROID_PLATFORM_TOOLS" platform-tools
part android-cmake "$ANDROID_CMAKE" "cmake/$ANDROID_CMAKE"
part android-ndk "$ANDROID_NDK" "ndk/$ANDROID_NDK"
# The compiler of the speech recogniser (packages/golpo_speech), pinned and checked in the same way, and owned by root as well.
sh "$root/tools/container/install-rust.sh" "${GOLPO_RUST_DIR:-/opt/golpo-rust}"
echo "ci: Android SDK ready in $sdk (platforms $ANDROID_COMPILE_SDK and $ANDROID_PLUGIN_SDK, build-tools $ANDROID_BUILD_TOOLS, NDK $ANDROID_NDK, CMake $ANDROID_CMAKE)"
df -h "$sdk"
