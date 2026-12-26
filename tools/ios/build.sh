#!/usr/bin/env bash
# `make build-ios-<flavour>` (usage: build.sh <flavour>): an UNSIGNED iOS simulator debug build of one
# build flavour of app/ with the pinned toolchain (fvm, else flutter on PATH), with the flavour's
# agreeing defines (tools/lib/flavour.sh). No flavour, or an unknown one, fails at once (exit 2) with
# the list of valid flavours.
#
# `--flavor` on iOS needs an Xcode scheme per flavour and configurations named Debug-<flavour> and
# Release-<flavour> (add-open-distribution task 1.5; app/ios/Runner.xcodeproj, app/ios/Flutter/*.xcconfig).
# Both flavours always pass `--flavor <flavour>`; a flavour whose scheme is missing refuses (exit 14), it
# never falls back to the base Runner scheme. After the build the app's and the Live Activity extension's
# bundle ids and display names are read from the built bundle and must be the flavour's (exit 24).
# macOS with Xcode only; no signing, no provisioning, no simulator boot, no install. The output path is
# defined once, as IOS_SIM_APP_PATH in tools/versions.env, and the
# minimum iOS version as IOS_MIN_VERSION. GOLPO_SKIP_BUILD=1 skips the build and GOLPO_IOS_APP
# overrides the .app path and GOLPO_IOS_SCHEMES_DIR the Xcode schemes folder (tests only).
#
# Exit codes: 0 ok; 2 no or unknown flavour; 14 the flavour's Xcode scheme is missing; 24 the built app
# or extension has another bundle id or display name than the flavour's; 10 not macOS; 11 Xcode missing or licence not accepted; 12 no iOS simulator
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

# --flavor always: the flavour's Xcode scheme must exist (see the header).
SCHEMES="${GOLPO_IOS_SCHEMES_DIR:-$REPO_ROOT/app/ios/Runner.xcodeproj/xcshareddata/xcschemes}"
if [[ ! -f "$SCHEMES/$FLAVOUR.xcscheme" ]]; then
  echo "error: the $FLAVOUR iOS flavour needs its Xcode scheme and configurations (app/ios/Runner.xcodeproj/xcshareddata/xcschemes/$FLAVOUR.xcscheme; add-open-distribution task 1.5); nothing was built" >&2
  exit 14
fi
FLAVOR_ARGS=(--flavor "$FLAVOUR")

if [[ "${GOLPO_SKIP_BUILD:-}" != "1" ]]; then
  echo "building: unsigned iOS simulator debug build, flavour $FLAVOUR, with $(toolchain_label)"
  (cd "$REPO_ROOT/app" && flutter_cmd build ios --simulator --debug --no-codesign "${FLAVOR_ARGS[@]}" "${FLAVOUR_DEFINES[@]}")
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

# The edition's own identity, for the app and for the Live Activity extension (they install beside the
# other edition only when both differ).
want_id="$(flavour_app_id "$FLAVOUR")"
want_name="$(flavour_ios_display_name "$FLAVOUR")"
ext_plist="$APP/PlugIns/GolpoDownloadsActivity.appex/Info.plist"
ext_get() { plutil -extract "$1" raw -o - "$ext_plist" 2>/dev/null || true; }
ext_id="$(ext_get CFBundleIdentifier)"
ext_min="$(ext_get MinimumOSVersion)"
if [[ "$bundle_id" != "$want_id" || "$(plist_get CFBundleDisplayName)" != "$want_name" ||
  "$ext_id" != "$want_id.LiveActivity" || "$(ext_get CFBundleDisplayName)" != "$want_name" ]]; then
  echo "error: the $FLAVOUR build has app '$bundle_id' / '$(plist_get CFBundleDisplayName)' and extension '$ext_id' / '$(ext_get CFBundleDisplayName)'; wanted '$want_id' / '$want_name' and '$want_id.LiveActivity'" >&2
  exit 24
fi
if [[ "$ext_min" != "$IOS_MIN_VERSION" ]]; then
  echo "error: $ext_plist has MinimumOSVersion '$ext_min', the pin is $IOS_MIN_VERSION" >&2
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
echo "flavour: $FLAVOUR"
echo "bundle id: $bundle_id"
echo "display name: $(plist_get CFBundleDisplayName)"
echo "extension bundle id: $ext_id"
echo "minimum iOS: $min_os"
echo "size: ${size} KiB"
echo "app: $APP"
