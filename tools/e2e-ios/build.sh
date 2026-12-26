#!/usr/bin/env bash
# Builds the test copy of the app (`me.nafiulis.golpo.e2e`, "Golpo test") for `make e2e-ios`, a debug build for the
# iOS simulator, and prints its path. The same code and defines as tools/e2e-android/build.sh. Not an edition: the
# Xcode project knows nothing of it. Flutter hands every variable named FLUTTER_XCODE_<SETTING> to xcodebuild as
# <SETTING>, and the two settings below are the ones that make an edition's ids and names (app/ios/Flutter/Open.xcconfig).
# Signed ad hoc, as Xcode does for any simulator app, without an account: an app built with --no-codesign has no
# keychain, and the plugin journeys use it. Nothing is installed and no simulator is started.
#
# The finished app is MOVED out of the folder it shares with `make build-ios-*`, so none of those can find it there.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck disable=SC1091 # resolved at runtime
source "$SCRIPT_DIR/../lib/toolchain.sh"
# shellcheck disable=SC1091 # resolved at runtime
source "$REPO_ROOT/tools/versions.env"

BUILT="$REPO_ROOT/$IOS_SIM_APP_PATH"
APP="${E2E_APP:-$REPO_ROOT/build/e2e-ios/Runner.app}"
rm -rf "$BUILT" "$APP"
(cd "$REPO_ROOT/app" && FLUTTER_XCODE_GOLPO_BUNDLE_ID_SUFFIX=.e2e FLUTTER_XCODE_GOLPO_DISPLAY_NAME="Golpo test" \
  flutter_cmd build ios --simulator --debug --flavor open --target integration_test/e2e/main.dart \
  --dart-define=GOLPO_FLAVOUR=open --dart-define=GOLPO_STORE_SAFE=false --dart-define=GOLPO_E2E=true)
if [[ ! -d "$BUILT" ]]; then
  echo "error: the test copy was not found at $BUILT" >&2
  exit 1
fi
mkdir -p "$(dirname "$APP")"
mv "$BUILT" "$APP"
echo "app (test copy): $APP"
