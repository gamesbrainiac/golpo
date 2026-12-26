#!/usr/bin/env bash
# Builds the device-test copy of the app (`me.nafiulis.golpo.e2e`, "Golpo test") for `make e2e-android` and prints
# its path. Not an edition: tools/lib/flavour.sh does not know it, and Gradle has the variant only while
# GOLPO_E2E=true is passed, in debug builds only (app/android/app/build.gradle.kts). It carries the store
# edition's defines, so there is no update check and no request to the releases repository. Nothing is installed.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck disable=SC1091 # resolved at runtime
source "$SCRIPT_DIR/../lib/toolchain.sh"
# shellcheck disable=SC1091 # resolved at runtime
source "$REPO_ROOT/tools/versions.env"
# shellcheck disable=SC1091 # resolved at runtime
source "$REPO_ROOT/tools/lib/flavour.sh"
flavour_defines store
# shellcheck disable=SC1091 # resolved at runtime
GOLPO_ANDROID_SDK_ONLY=1 source "$SCRIPT_DIR/../android/env.sh" || exit 1

APK="$REPO_ROOT/app/build/app/outputs/flutter-apk/app-e2e-debug.apk"
rm -f "$APK"
node "$SCRIPT_DIR/fixtures.mjs"
(cd "$REPO_ROOT/app" && flutter_cmd build apk --debug --flavor e2e --target integration_test/e2e/main.dart \
  "${FLAVOUR_DEFINES[@]}" --dart-define=GOLPO_E2E=true)
if [[ ! -f "$APK" ]]; then
  echo "error: the test copy was not found at $APK" >&2
  exit 1
fi
echo "APK (test copy): $APK"
