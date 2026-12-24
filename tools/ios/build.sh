#!/usr/bin/env bash
# `make build-ios-<flavour>` (usage: build.sh <flavour>): an UNSIGNED iOS simulator debug build of one
# build flavour of app/ with the pinned toolchain (fvm, else flutter on PATH), with the flavour's
# agreeing defines (tools/lib/flavour.sh). No flavour, or an unknown one, fails at once (exit 2) with
# the list of valid flavours.
#
# `--flavor` on iOS needs an Xcode scheme per flavour (add-open-distribution task 1.5; Flutter refuses
# `--flavor` when the project has no custom schemes). Until those schemes exist
# (app/ios/Runner.xcodeproj/xcshareddata/xcschemes/<flavour>.xcscheme) the store build runs without
# `--flavor`, through the Runner scheme, and is the same app as before (base bundle id); the open
# build refuses (exit 14) rather than produce an app with the store's bundle id. Once the scheme of
# a flavour exists, `--flavor <flavour>` is passed. macOS with Xcode only; no signing, no provisioning, no simulator boot,
# no install. The output path is defined once, as IOS_SIM_APP_PATH in tools/versions.env, and the
# minimum iOS version as IOS_MIN_VERSION. GOLPO_SKIP_BUILD=1 skips the build and GOLPO_IOS_APP
# overrides the .app path and GOLPO_IOS_SCHEMES_DIR the Xcode schemes folder (tests only).
#
# Exit codes: 0 ok; 2 no or unknown flavour; 14 the flavour's Xcode scheme is missing (open, before
# task 1.5); 10 not macOS; 11 Xcode missing or licence not accepted; 12 no iOS simulator
# SDK; 13 CocoaPods needed but not installed; 20 .app missing after the build; 21 not a simulator
# build for this host; 22 MinimumOSVersion differs from IOS_MIN_VERSION; 23 Xcode project or
# Podfile differs from IOS_MIN_VERSION; any other non-zero: the flutter build failed.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"

# shellcheck disable=SC1091 # resolved at runtime
source "$REPO_ROOT/tools/versions.env"
# shellcheck disable=SC1091 # resolved at runtime
source "$REPO_ROOT/tools/lib/flavour.sh"
FLAVOUR="${1:-}"
flavour_require "$FLAVOUR" build-ios
flavour_defines "$FLAVOUR"

# First, before anything else runs: iOS builds need macOS.
if [[ "$(uname -s)" != "Darwin" ]]; then
  echo "error: iOS builds need macOS with Xcode (this host is $(uname -s)); nothing was built" >&2
  exit 10
fi

# shellcheck disable=SC1091 # resolved at runtime
source "$SCRIPT_DIR/../lib/toolchain.sh"

APP="${GOLPO_IOS_APP:-$REPO_ROOT/$IOS_SIM_APP_PATH}"

if [[ "${GOLPO_SKIP_BUILD:-}" != "1" ]]; then
  if ! command -v xcodebuild >/dev/null 2>&1 || ! xcodebuild -version >/dev/null 2>&1; then
    echo "error: Xcode is not installed or not selected (install Xcode, then: sudo xcode-select -s /Applications/Xcode.app)" >&2
    exit 11
  fi
  if ! xcodebuild -license check >/dev/null 2>&1; then
    echo "error: the Xcode licence is not accepted (run: sudo xcodebuild -license accept)" >&2
    exit 11
  fi
  if ! xcrun --sdk iphonesimulator --show-sdk-path >/dev/null 2>&1; then
    echo "error: no iOS simulator SDK installed (Xcode > Settings > Components, or: xcodebuild -downloadPlatform iOS)" >&2
    exit 12
  fi
fi

# The deployment target must agree with the pin: the Xcode project, and the Podfile when there is one.
mismatch=0
targets="$(sed -n 's/^[[:space:]]*IPHONEOS_DEPLOYMENT_TARGET = \([^;]*\);.*/\1/p' "$REPO_ROOT/app/ios/Runner.xcodeproj/project.pbxproj" | sort -u)"
if [[ "$targets" != "$IOS_MIN_VERSION" ]]; then
  echo "error: app/ios/Runner.xcodeproj has IPHONEOS_DEPLOYMENT_TARGET '$(echo $targets)', the pin is $IOS_MIN_VERSION (tools/versions.env)" >&2
  mismatch=1
fi
podfile="$REPO_ROOT/app/ios/Podfile"
if [[ -f "$podfile" ]]; then
  if ! grep -Eq "^[[:space:]]*platform :ios, ['\"]$IOS_MIN_VERSION['\"]" "$podfile"; then
    echo "error: app/ios/Podfile does not say platform :ios, '$IOS_MIN_VERSION' (the pin)" >&2
    mismatch=1
  fi
  if [[ "${GOLPO_SKIP_BUILD:-}" != "1" ]] && ! command -v pod >/dev/null 2>&1; then
    echo "error: app/ios/Podfile exists but CocoaPods (pod) is not installed" >&2
    exit 13
  fi
fi
[[ "$mismatch" -eq 0 ]] || exit 23

# --flavor only once the flavour's Xcode scheme exists (task 1.5); see the header.
FLAVOR_ARGS=()
SCHEMES="${GOLPO_IOS_SCHEMES_DIR:-$REPO_ROOT/app/ios/Runner.xcodeproj/xcshareddata/xcschemes}"
if [[ -f "$SCHEMES/$FLAVOUR.xcscheme" ]]; then
  FLAVOR_ARGS=(--flavor "$FLAVOUR")
elif [[ "$FLAVOUR" != "store" ]]; then
  echo "error: the $FLAVOUR iOS flavour needs its Xcode scheme and configurations (app/ios/Runner.xcodeproj/xcshareddata/xcschemes/$FLAVOUR.xcscheme; add-open-distribution task 1.5); nothing was built" >&2
  exit 14
fi

if [[ "${GOLPO_SKIP_BUILD:-}" != "1" ]]; then
  echo "building: unsigned iOS simulator debug build, flavour $FLAVOUR, with $(toolchain_label)"
  (cd "$REPO_ROOT/app" && flutter_cmd build ios --simulator --debug --no-codesign ${FLAVOR_ARGS[@]+"${FLAVOR_ARGS[@]}"} "${FLAVOUR_DEFINES[@]}")
fi

if [[ ! -d "$APP" ]]; then
  echo "error: simulator app not found at $APP" >&2
  exit 20
fi
plist="$APP/Info.plist"
plist_get() { plutil -extract "$1" raw -o - "$plist" 2>/dev/null || true; }

bundle_id="$(plist_get CFBundleIdentifier)"
min_os="$(plist_get MinimumOSVersion)"
if [[ "$min_os" != "$IOS_MIN_VERSION" ]]; then
  echo "error: $plist has MinimumOSVersion '$min_os', the pin is $IOS_MIN_VERSION" >&2
  exit 22
fi

exe="$APP/$(plist_get CFBundleExecutable)"
case "$(uname -m)" in arm64) arch=arm64 ;; *) arch="$(uname -m)" ;; esac
if command -v vtool >/dev/null 2>&1 && command -v lipo >/dev/null 2>&1; then
  if ! vtool -show-build "$exe" 2>/dev/null | grep -Eq "platform (IOSSIMULATOR|8)\b"; then
    echo "error: $exe is not an iOS simulator binary" >&2
    exit 21
  fi
  if [[ " $(lipo -archs "$exe" 2>/dev/null || true) " != *" $arch "* ]]; then
    echo "error: $exe has no $arch slice (host architecture)" >&2
    exit 21
  fi
  echo "binary: iOS simulator, $arch"
else
  echo "warning: vtool or lipo not found: SKIPPED the check that the binary is a simulator build for $arch" >&2
fi

size="$(du -sk "$APP" | cut -f1)"
echo "bundle id: $bundle_id"
echo "minimum iOS: $min_os"
echo "size: ${size} KiB"
echo "app: $APP"
