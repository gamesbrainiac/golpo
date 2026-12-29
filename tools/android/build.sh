#!/usr/bin/env bash
# `make build-android-<flavour>`: builds the debug APK of one build flavour (store or open; usage:
# build.sh <flavour>) with the pinned toolchain (fvm, or plain flutter where fvm is absent), always
# with `--flavor <flavour>` and the agreeing defines of tools/lib/flavour.sh, checks that it is a
# valid APK (and, with aapt, that its application id is the flavour's) and prints its path. No
# flavour, or an unknown one, fails at once (exit 2) with the list of valid flavours. The paths are
# defined once, as APK_DEBUG_PATH_STORE / APK_DEBUG_PATH_OPEN in tools/versions.env.
# An optional second argument `profile` builds the optimised profile APK instead (tools/android/build-test.sh uses it).
# GOLPO_SKIP_BUILD=1 skips the build (tests only); GOLPO_APK overrides the APK path (tests only).
# Container builds (GOLPO_IN_CONTAINER=1): GOLPO_GRADLE_JVMARGS, when set, is written to
# $GRADLE_USER_HOME/gradle.properties, which overrides the project's org.gradle.jvmargs without
# editing app/android/gradle.properties.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck disable=SC1091 # resolved at runtime
source "$SCRIPT_DIR/../lib/toolchain.sh"
# shellcheck disable=SC1091 # resolved at runtime
source "$REPO_ROOT/tools/versions.env"
# shellcheck disable=SC1091 # resolved at runtime
source "$REPO_ROOT/tools/lib/flavour.sh"

FLAVOUR="${1:-}"
flavour_require "$FLAVOUR" build-android
flavour_defines "$FLAVOUR"
MODE="${2:-debug}"
case "$MODE" in
  debug | profile) ;;
  *) echo "error: unknown build mode \"$MODE\"; valid modes: debug, profile" >&2; exit 2 ;;
esac
WANT_APP_ID="$(flavour_app_id "$FLAVOUR")"

# A build needs the SDK directory, not adb.
# shellcheck disable=SC1091 # resolved at runtime
GOLPO_ANDROID_SDK_ONLY=1 source "$SCRIPT_DIR/env.sh" || exit 1

APK="${GOLPO_APK:-$REPO_ROOT/$(flavour_apk_path "$FLAVOUR" "$MODE")}"

if [[ "${GOLPO_SKIP_BUILD:-}" != "1" ]]; then
  if [[ -n "${GOLPO_GRADLE_JVMARGS:-}" && "${GOLPO_IN_CONTAINER:-}" == "1" ]]; then
    gradle_home="${GRADLE_USER_HOME:-$HOME/.gradle}"
    mkdir -p "$gradle_home"
    printf 'org.gradle.jvmargs=%s\n' "$GOLPO_GRADLE_JVMARGS" > "$gradle_home/gradle.properties"
    echo "gradle: org.gradle.jvmargs=$GOLPO_GRADLE_JVMARGS (container override in $gradle_home/gradle.properties)"
  fi
  echo "building: $MODE APK, flavour $FLAVOUR (${FLAVOUR_DEFINES[*]})"
  (cd "$REPO_ROOT/app" && flutter_cmd build apk "--$MODE" --flavor "$FLAVOUR" "${FLAVOUR_DEFINES[@]}")
fi

if [[ ! -f "$APK" ]]; then
  echo "error: $MODE APK not found at $APK" >&2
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
  if [[ -n "$app_id" ]]; then
    echo "app id: $app_id"
    if [[ "$app_id" != "$WANT_APP_ID" ]]; then
      echo "error: $APK has application id $app_id; the $FLAVOUR flavour's is $WANT_APP_ID" >&2
      exit 1
    fi
  fi
fi
echo "flavour: $FLAVOUR"
echo "size: $size bytes"
echo "APK: $APK"
