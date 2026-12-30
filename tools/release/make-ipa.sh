#!/usr/bin/env bash
# `make release-ios-open TAG=v1.4.0` (add-open-distribution task 3.2): builds the open edition for iPhone on this Mac with
# the pinned toolchain, `flutter build ios --release --flavor open --no-codesign` with the version name and build number
# tools/release/version.mjs computes from the tag, and packs it as an UNSIGNED IPA that people sign themselves (AltStore,
# SideStore): `Payload/Runner.app` in a reproducible zip, named golpo-open-<version>.ipa (assets.mjs, ipaName).
#
# Between the build and the zip the copy of Runner.app is cleaned (make-ipa.mjs prepare): the linker's debug map is stripped
# (it holds paths of this Mac), the `_CodeSignature` folders of the frameworks are deleted and any signature other than the
# linker's own ad hoc one is taken off. Then the finished IPA is checked as a file (tools/release/ipa-check.mjs): bundle ids,
# version, build number, minimum iOS, display name, arm64 device binaries, no signing artefact, no debug build, no path of
# this Mac. This script never signs, never asks for an Apple account, never touches the keychain, never opens a simulator or
# a device, never creates or pushes a git tag and publishes nothing.
#
# BUILD-RECORD.json (build-record.mjs, the format of the Android command) names the source commit and the SHA-256 of the IPA.
#
# Output: build/release/ios-open/ (git-ignored). A run empties it first (before anything can refuse it); a refusal, a failed
# build or a failed check leaves it empty, so no older IPA can look like a result.
# Usage: make-ipa.sh <tag> [<ledger directory>]      exit 0 ok, 1 build or check failed, 2 usage, refused.
# GOLPO_IN_CONTAINER=1 is refused: an iOS build needs a Mac with Xcode, never a container.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck disable=SC1091 # resolved at runtime
source "$SCRIPT_DIR/../lib/toolchain.sh"
# shellcheck disable=SC1091 # resolved at runtime
source "$REPO_ROOT/tools/versions.env"
# shellcheck disable=SC1091 # resolved at runtime
source "$REPO_ROOT/tools/lib/flavour.sh"

TAG="${1:-}"
LEDGER="${2:-}"
OUT="$REPO_ROOT/build/release/ios-open"
STAGE="$REPO_ROOT/build/release/ios-open-stage"
BUILT_APP="$REPO_ROOT/app/build/ios/iphoneos/Runner.app"

# A run starts from an empty folder; whatever ends the run, a failure leaves it empty again.
rm -rf "$OUT" "$STAGE"
mkdir -p "$OUT"
ok=0
cleanup() {
  rm -rf "$STAGE"
  if [[ "$ok" != "1" ]]; then
    rm -rf "$OUT"
    mkdir -p "$OUT"
    echo "release-ios-open: no result: $OUT is empty, no IPA of this run exists" >&2
  fi
}
trap cleanup EXIT

if [[ "${GOLPO_IN_CONTAINER:-}" == "1" ]]; then
  echo "release-ios-open: an iOS build needs a Mac with Xcode and cannot run in the container. Run it natively on the Mac: make release-ios-open TAG=<tag>" >&2
  exit 2
fi
if [[ "$(uname -s)" != "Darwin" ]]; then
  echo "release-ios-open: this host is $(uname -s); an iOS build needs macOS with Xcode; nothing was built" >&2
  exit 2
fi
if [[ -z "$TAG" ]]; then
  echo "release-ios-open: no tag; usage: make release-ios-open TAG=v1.4.0 (or v1.5.0-rc.1). The tag is only a version source: no git tag is created or pushed." >&2
  exit 2
fi
# The version, or a refusal with the reason (malformed tag, code not above the released ones).
version_args=("$SCRIPT_DIR/version.mjs" "$TAG")
[[ -n "$LEDGER" ]] && version_args+=(--ledger "$LEDGER")
if ! VERSION="$(node "${version_args[@]}")"; then
  echo "release-ios-open: no valid version from the tag '$TAG'; nothing was built" >&2
  exit 2
fi
VERSION_NAME="${VERSION%% *}"
VERSION_CODE="${VERSION##* }"
# (through the environment: assets.mjs takes the second word of argv for its own command line)
IPA_NAME="$(ASSETS_MODULE="$SCRIPT_DIR/assets.mjs" ASSETS_VERSION="$VERSION_NAME" node -e "import(process.env.ASSETS_MODULE).then((m) => console.log(m.ipaName(process.env.ASSETS_VERSION)))")"

if ! command -v xcodebuild >/dev/null 2>&1 || ! xcodebuild -version >/dev/null 2>&1; then
  echo "release-ios-open: Xcode is not installed or not selected (install Xcode, then: sudo xcode-select -s /Applications/Xcode.app); nothing was built" >&2
  exit 2
fi
if ! xcodebuild -license check >/dev/null 2>&1; then
  echo "release-ios-open: the Xcode licence is not accepted (run: sudo xcodebuild -license accept); nothing was built" >&2
  exit 2
fi
if ! xcrun --sdk iphoneos --show-sdk-path >/dev/null 2>&1; then
  echo "release-ios-open: no iOS device SDK installed (Xcode > Settings > Components, or: xcodebuild -downloadPlatform iOS); nothing was built" >&2
  exit 2
fi
if [[ ! -f "$REPO_ROOT/app/ios/Runner.xcodeproj/xcshareddata/xcschemes/open.xcscheme" ]]; then
  echo "release-ios-open: the open iOS flavour has no Xcode scheme (app/ios/Runner.xcodeproj/xcshareddata/xcschemes/open.xcscheme); nothing was built" >&2
  exit 2
fi

# The plugins this build will hold: signed by the owner, or none while the app holds the TEST ONLY key.
node "$SCRIPT_DIR/first-party-packages.mjs" release-ready --root "$REPO_ROOT" || exit 1

# The source as it is before the build; BUILD-RECORD.json compares it with the source after the build.
SOURCE_STATE="$(node "$SCRIPT_DIR/build-record.mjs" state --root "$REPO_ROOT")"

flavour_defines open
echo "release-ios-open: version $VERSION_NAME, build number $VERSION_CODE (tag $TAG); UNSIGNED build for people to sign themselves"

rm -rf "$REPO_ROOT/app/build/ios/iphoneos"
echo "release-ios-open: building (flutter build ios --release --flavor open --no-codesign), $(toolchain_label)"
started=$SECONDS
(cd "$REPO_ROOT/app" && flutter_cmd build ios --release --flavor open --no-codesign "${FLAVOUR_DEFINES[@]}" \
  --build-name "$VERSION_NAME" --build-number "$VERSION_CODE") || {
  echo "release-ios-open: the build failed" >&2
  exit 1
}
if [[ ! -f "$BUILT_APP/Info.plist" ]]; then
  echo "release-ios-open: the build left no app at $BUILT_APP" >&2
  exit 1
fi
echo "release-ios-open: built in $((SECONDS - started)) s"

# Work on a copy, never on the build folder. (cp -R keeps symbolic links as links.)
mkdir -p "$STAGE"
cp -R "$BUILT_APP" "$STAGE/Runner.app"
echo "release-ios-open: taking signatures and paths of this Mac out of the copy"
node "$SCRIPT_DIR/make-ipa.mjs" prepare --app "$STAGE/Runner.app" || {
  echo "release-ios-open: cleaning the copy failed" >&2
  exit 1
}
echo "release-ios-open: packing $IPA_NAME"
node "$SCRIPT_DIR/make-ipa.mjs" pack --app "$STAGE/Runner.app" --out "$OUT/$IPA_NAME" || {
  echo "release-ios-open: packing failed" >&2
  exit 1
}

echo "release-ios-open: checking the IPA"
node "$SCRIPT_DIR/ipa-check.mjs" --ipa "$OUT/$IPA_NAME" --name "$VERSION_NAME" --code "$VERSION_CODE" --root "$REPO_ROOT" || exit 1
node "$SCRIPT_DIR/../guardrails/no-dev-trust.mjs" "$OUT/$IPA_NAME" || exit 1
node "$SCRIPT_DIR/first-party-packages.mjs" release-artefact --root "$REPO_ROOT" --flavour open "$OUT/$IPA_NAME" || exit 1
node "$SCRIPT_DIR/build-record.mjs" write --root "$REPO_ROOT" --dir "$OUT" --name "$VERSION_NAME" --code "$VERSION_CODE" --started "$SOURCE_STATE" --files "$IPA_NAME" || exit 1
ok=1
echo "release-ios-open: done in $SECONDS s; $OUT/$IPA_NAME (unsigned: AltStore or SideStore signs it on the user's side)"
