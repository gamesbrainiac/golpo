#!/usr/bin/env bash
# `make build-android`: builds the debug APK with the pinned toolchain (fvm, or plain flutter
# where fvm is absent), checks that it is a valid APK and prints its path. The path is defined
# once, as APK_DEBUG_PATH in tools/versions.env. GOLPO_SKIP_BUILD=1 skips the build (tests only);
# GOLPO_APK overrides the APK path (tests only).
# Container builds (GOLPO_IN_CONTAINER=1): GOLPO_GRADLE_JVMARGS, when set, is written to
# $GRADLE_USER_HOME/gradle.properties, which overrides the project's org.gradle.jvmargs without
# editing app/android/gradle.properties.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck disable=SC1091 # resolved at runtime
source "$SCRIPT_DIR/../lib/toolchain.sh"
# shellcheck disable=SC1091 # resolved at runtime
source "$REPO_ROOT/tools/versions.env"

# A build needs the SDK directory, not adb.
# shellcheck disable=SC1091 # resolved at runtime
GOLPO_ANDROID_SDK_ONLY=1 source "$SCRIPT_DIR/env.sh" || exit 1

APK="${GOLPO_APK:-$REPO_ROOT/$APK_DEBUG_PATH}"

if [[ "${GOLPO_SKIP_BUILD:-}" != "1" ]]; then
  if [[ -n "${GOLPO_GRADLE_JVMARGS:-}" && "${GOLPO_IN_CONTAINER:-}" == "1" ]]; then
    gradle_home="${GRADLE_USER_HOME:-$HOME/.gradle}"
    mkdir -p "$gradle_home"
    printf 'org.gradle.jvmargs=%s\n' "$GOLPO_GRADLE_JVMARGS" > "$gradle_home/gradle.properties"
    echo "gradle: org.gradle.jvmargs=$GOLPO_GRADLE_JVMARGS (container override in $gradle_home/gradle.properties)"
  fi
  (cd "$REPO_ROOT/app" && flutter_cmd build apk --debug)
fi

if [[ ! -f "$APK" ]]; then
  echo "error: debug APK not found at $APK" >&2
  exit 1
fi
# (list into a variable first: `grep -q` closing the pipe early would fail under pipefail)
if command -v unzip >/dev/null 2>&1 && ! { listing="$(unzip -l "$APK" 2>/dev/null || true)"; [[ "$listing" == *" AndroidManifest.xml"* ]]; }; then
  echo "error: $APK is not a valid APK (no AndroidManifest.xml)" >&2
  exit 1
fi

size="$(wc -c < "$APK" | tr -d ' ')"
aapt=""
if [[ -n "${ANDROID_HOME:-}" ]]; then
  aapt="$(find "$ANDROID_HOME/build-tools" -name aapt -type f 2>/dev/null | sort | tail -1 || true)"
fi
if [[ -n "$aapt" ]]; then
  app_id="$("$aapt" dump badging "$APK" 2>/dev/null | sed -n "s/^package: name='\([^']*\)'.*/\1/p" | head -1 || true)"
  [[ -n "$app_id" ]] && echo "app id: $app_id"
fi
echo "size: $size bytes"
echo "APK: $APK"
