#!/usr/bin/env bash
# The two STORE builds of a release (add-open-distribution task 4.6), started by the build step of `make release-prepare`
# inside the clean copy of the tagged commit (tools/release/build-step.mjs); they can be run by hand too:
#
#   build-store.sh aab <tag>      flutter build appbundle --release --flavor store    -> build/release/android-store/golpo-store-<version>.aab
#   build-store.sh archive <tag>  flutter build ipa --release --flavor store --no-codesign
#                                                                          -> build/release/ios-store/golpo-store-<version>.xcarchive
#
# NOTHING IS SIGNED HERE. The AAB carries the placeholder (debug) signature of the release build type, which Google Play
# does not accept and never will: the owner uploads it to Play Console, which signs with its own key. The archive is
# UNSIGNED (`--no-codesign`): `flutter build ipa` then leaves the .xcarchive and no IPA, and the owner exports and signs it
# in Xcode with the owner's own Apple account. This script never asks for an account, never touches the keychain, never
# creates a key, a git tag or a release, and publishes nothing.
#
# The version name and build number are the ones tools/release/version.mjs computes from the tag (the same as the open
# edition's, so a store build and an open build of one tag are the same version). A run empties its output folder first;
# a refusal or a failed build leaves it empty, so no older file can look like a result.
# Usage: build-store.sh aab|archive <tag>      exit 0 ok, 1 build failed, 2 usage or refused.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck disable=SC1091 # resolved at runtime
source "$SCRIPT_DIR/../lib/toolchain.sh"
# shellcheck disable=SC1091 # resolved at runtime
source "$REPO_ROOT/tools/versions.env"
# shellcheck disable=SC1091 # resolved at runtime
source "$REPO_ROOT/tools/lib/flavour.sh"

KIND="${1:-}"
TAG="${2:-}"
case "$KIND" in
  aab) OUT="$REPO_ROOT/build/release/android-store" ;;
  archive) OUT="$REPO_ROOT/build/release/ios-store" ;;
  *)
    echo "release-store: usage: build-store.sh aab|archive <tag>" >&2
    exit 2
    ;;
esac

rm -rf "$OUT"
mkdir -p "$OUT"
ok=0
cleanup() {
  if [[ "$ok" != "1" ]]; then
    rm -rf "$OUT"
    mkdir -p "$OUT"
    echo "release-store: no result: $OUT is empty" >&2
  fi
}
trap cleanup EXIT

if [[ "${GOLPO_IN_CONTAINER:-}" == "1" ]]; then
  echo "release-store: the podman path is not available; run it natively on the Mac" >&2
  exit 2
fi
if [[ -z "$TAG" ]]; then
  echo "release-store: no tag; usage: build-store.sh $KIND v1.4.0. The tag is only a version source: no git tag is created or pushed." >&2
  exit 2
fi
if ! VERSION="$(node "$SCRIPT_DIR/version.mjs" "$TAG")"; then
  echo "release-store: no valid version from the tag '$TAG'; nothing was built" >&2
  exit 2
fi
VERSION_NAME="${VERSION%% *}"
VERSION_CODE="${VERSION##* }"

# The plugins this build will hold: signed by the owner, or none while the app holds the TEST ONLY key.
node "$SCRIPT_DIR/first-party-packages.mjs" release-ready --root "$REPO_ROOT" || exit 1

# The finished file, not the build folder: development hosts, development CA, debug network configuration, debug kernel.
# A finding ends the run, and the trap then empties the output folder.
check_trust() {
  node "$SCRIPT_DIR/../guardrails/no-dev-trust.mjs" "$1" || {
    echo "release-store: the finished file holds development trust, or could not be checked" >&2
    return 1
  }
}
# Exactly the signed plugins of a store build: none that only the open edition has (complete-book-details D8).
check_plugins() {
  node "$SCRIPT_DIR/first-party-packages.mjs" release-artefact --root "$REPO_ROOT" --flavour store "$1" || {
    echo "release-store: the finished file does not hold the plugins of a store build" >&2
    return 1
  }
}

flavour_defines store
started=$SECONDS
if [[ "$KIND" == "aab" ]]; then
  GOLPO_ANDROID_SDK_ONLY=1
  export GOLPO_ANDROID_SDK_ONLY
  # shellcheck disable=SC1091 # resolved at runtime
  source "$REPO_ROOT/tools/android/env.sh" || exit 2
  BUILT="$REPO_ROOT/app/build/app/outputs/bundle/storeRelease/app-store-release.aab"
  rm -f "$BUILT"
  echo "release-store: building the store AAB, version $VERSION_NAME, version code $VERSION_CODE (tag $TAG); placeholder (debug) signature"
  (cd "$REPO_ROOT/app" && flutter_cmd build appbundle --release --flavor store "${FLAVOUR_DEFINES[@]}" \
    --build-name "$VERSION_NAME" --build-number "$VERSION_CODE") || {
    echo "release-store: the AAB build failed" >&2
    exit 1
  }
  if [[ ! -f "$BUILT" ]]; then
    echo "release-store: the build left no AAB at $BUILT" >&2
    exit 1
  fi
  cp "$BUILT" "$OUT/golpo-store-$VERSION_NAME.aab"
  check_trust "$OUT/golpo-store-$VERSION_NAME.aab" || exit 1
  check_plugins "$OUT/golpo-store-$VERSION_NAME.aab" || exit 1
  echo "release-store: built in $((SECONDS - started)) s: $OUT/golpo-store-$VERSION_NAME.aab"
else
  if [[ "$(uname -s)" != "Darwin" ]]; then
    echo "release-store: this host is $(uname -s); an iOS archive needs macOS with Xcode; nothing was built" >&2
    exit 2
  fi
  BUILT="$REPO_ROOT/app/build/ios/archive/Runner.xcarchive"
  rm -rf "$REPO_ROOT/app/build/ios/archive"
  echo "release-store: building the UNSIGNED store archive (flutter build ipa --flavor store --no-codesign), version $VERSION_NAME, build number $VERSION_CODE"
  (cd "$REPO_ROOT/app" && flutter_cmd build ipa --release --flavor store --no-codesign "${FLAVOUR_DEFINES[@]}" \
    --build-name "$VERSION_NAME" --build-number "$VERSION_CODE") || {
    echo "release-store: the archive build failed" >&2
    exit 1
  }
  if [[ ! -f "$BUILT/Info.plist" ]]; then
    echo "release-store: the build left no archive at $BUILT" >&2
    exit 1
  fi
  # (cp -R keeps symbolic links as links)
  cp -R "$BUILT" "$OUT/golpo-store-$VERSION_NAME.xcarchive"
  check_trust "$OUT/golpo-store-$VERSION_NAME.xcarchive" || exit 1
  check_plugins "$OUT/golpo-store-$VERSION_NAME.xcarchive" || exit 1
  echo "release-store: built in $((SECONDS - started)) s: $OUT/golpo-store-$VERSION_NAME.xcarchive"
fi
ok=1
