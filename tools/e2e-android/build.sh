#!/usr/bin/env bash
# Builds the device-test copy of the app (`me.nafiulis.golpo.e2e`, "Golpo test") for `make e2e-android` and prints
# its path. Not an edition: tools/lib/flavour.sh does not know it, and Gradle has the variant only while
# GOLPO_E2E=true is passed, never in release builds (app/android/app/build.gradle.kts). MODE is debug (default) or profile. It has the open
# edition's code, because the journey `plugin-journey` installs a plugin from a file and the store edition is compiled
# without that. It names no GOLPO_RELEASES_REPO, so there is no update check and no request to the releases repository.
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
APK="$REPO_ROOT/app/build/app/outputs/flutter-apk/app-e2e-$MODE.apk"
rm -f "$APK"
node "$SCRIPT_DIR/fixtures.mjs"
(cd "$REPO_ROOT/app" && flutter_cmd build apk "--$MODE" --flavor e2e --target integration_test/e2e/main.dart \
  --dart-define=GOLPO_FLAVOUR=open --dart-define=GOLPO_STORE_SAFE=false --dart-define=GOLPO_E2E=true)
if [[ ! -f "$APK" ]]; then
  echo "error: the test copy was not found at $APK" >&2
  exit 1
fi
echo "APK (test copy): $APK"
