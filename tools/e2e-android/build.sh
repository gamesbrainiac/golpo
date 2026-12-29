#!/usr/bin/env bash
# Builds the device-test copy of the app (`me.nafiulis.golpo.e2e`, "Golpo test") for `make e2e-android` and prints
# its path. Not an edition: tools/lib/flavour.sh does not know it, and Gradle has the variant only while
# GOLPO_E2E=true is passed, never in release builds (app/android/app/build.gradle.kts). MODE is debug (default) or profile. It has the open
# edition's code, because the journeys expect its plugins at the first start (the store edition starts without plugins). It names no GOLPO_RELEASES_REPO, so there is no update check and no request to the releases repository.
# E2E_MOCK_STORE=1 (`make e2e-android TARGET=emulator`) makes the one copy that can reach the mock store on this computer:
# a debug build with the development defines of tools/android/build-dev.sh, which asks for the CA that
# tools/mock-store/pki/gen.sh made.
# Nothing is installed. The iOS counterpart is tools/e2e-ios/build.sh.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck disable=SC1091 # resolved at runtime
source "$SCRIPT_DIR/../lib/toolchain.sh"
# shellcheck disable=SC1091 # resolved at runtime
source "$REPO_ROOT/tools/versions.env"
# shellcheck disable=SC1091 # resolved at runtime
GOLPO_ANDROID_SDK_ONLY=1 source "$SCRIPT_DIR/../android/env.sh" || exit 1

MODE="${MODE:-debug}"
if [[ "$MODE" != debug && "$MODE" != profile ]]; then
  echo "error: MODE is debug or profile, not '$MODE'" >&2
  exit 2
fi
dev_defines=()
if [[ "${E2E_MOCK_STORE:-}" == 1 ]]; then
  if [[ "$MODE" != debug ]]; then
    echo "error: only a debug build can trust the mock store, not MODE=$MODE" >&2
    exit 2
  fi
  # The emulator's address of this computer and this checkout's CA, whatever the caller's environment says.
  printed="$(DEV_HOST_ADDRESS=10.0.2.2 DEV_CA="" DEV_FIXTURES="" "$REPO_ROOT/tools/android/build-dev.sh" --defines)"
  while IFS= read -r define; do dev_defines+=("$define"); done <<<"$printed"
fi
APK="$REPO_ROOT/app/build/app/outputs/flutter-apk/app-e2e-$MODE.apk"
rm -f "$APK"
node "$SCRIPT_DIR/fixtures.mjs"
(cd "$REPO_ROOT/app" && flutter_cmd build apk "--$MODE" --flavor e2e --target integration_test/e2e/main.dart \
  --dart-define=GOLPO_FLAVOUR=open --dart-define=GOLPO_E2E=true ${dev_defines[@]+"${dev_defines[@]}"})
if [[ ! -f "$APK" ]]; then
  echo "error: the test copy was not found at $APK" >&2
  exit 1
fi
echo "APK (test copy): $APK"
