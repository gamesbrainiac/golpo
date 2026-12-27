#!/usr/bin/env bash
# `make release-android-open TAG=v1.4.0` (add-open-distribution task 2.3): builds the open edition's release APKs
# natively on this machine with the pinned toolchain: one universal and one per ABI (arm64-v8a, armeabi-v7a, x86_64),
# each by its own `flutter build apk --release --flavor open --target-platform ...` (never `--split-per-abi`), so that
# all four carry the same application id and the same version code, the ones tools/release/version.mjs computes from
# the tag. Then it checks what it built (tools/release/android-open-check.mjs) and prints name, size and SHA-256.
#
# PLACEHOLDER: the release build type is signed with the DEBUG key (app/android/app/build.gradle.kts). The files are named
# PLACEHOLDER-DEBUG-SIGNED-golpo-open-<version>-<abi>.apk and README-NOT-PUBLISHABLE.txt lies beside them. Task 2.5 signs
# the real files with the owner's key on the owner's machine; this script never creates, asks for or stores a key, never
# creates or pushes a git tag, and publishes nothing.
#
# BUILD-RECORD.json (build-record.mjs) names the source commit and the SHA-256 of each file: the signing step needs it.
#
# Output: build/release/android-open/ (git-ignored). A run empties it first (before anything can refuse it); a refusal, a
# failed build or a failed check leaves it empty, so no older APK can look like a result.
# Usage: build-android-open.sh <tag> [<ledger directory>]      exit 0 ok, 1 build or check failed, 2 usage, refused.
# GOLPO_IN_CONTAINER=1 is refused: the podman path waits for bootstrap-foundation 3.11.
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
OUT="$REPO_ROOT/build/release/android-open"
ABIS=(arm64-v8a armeabi-v7a x86_64)
# (no associative array: macOS ships bash 3.2)
platform_of() {
  case "$1" in
    arm64-v8a) echo android-arm64 ;;
    armeabi-v7a) echo android-arm ;;
    x86_64) echo android-x64 ;;
  esac
}
PREFIX="PLACEHOLDER-DEBUG-SIGNED-"

# A run starts from an empty folder; whatever ends the run, a failure leaves it empty again.
rm -rf "$OUT"
mkdir -p "$OUT"
ok=0
cleanup() {
  if [[ "$ok" != "1" ]]; then
    rm -rf "$OUT"
    mkdir -p "$OUT"
    echo "release-android-open: no result: $OUT is empty, no APK of this run exists" >&2
  fi
}
trap cleanup EXIT

if [[ "${GOLPO_IN_CONTAINER:-}" == "1" ]]; then
  echo "release-android-open: the podman path is not available yet: it waits for bootstrap-foundation task 3.11 (the container Android build). Run it natively: make release-android-open TAG=<tag>" >&2
  exit 2
fi
if [[ -z "$TAG" ]]; then
  echo "release-android-open: no tag; usage: make release-android-open TAG=v1.4.0 (or v1.5.0-rc.1). The tag is only a version source: no git tag is created or pushed." >&2
  exit 2
fi
# The version, or a refusal with the reason (malformed tag, code not above the released ones).
version_args=("$SCRIPT_DIR/version.mjs" "$TAG")
[[ -n "$LEDGER" ]] && version_args+=(--ledger "$LEDGER")
if ! VERSION="$(node "${version_args[@]}")"; then
  echo "release-android-open: no valid version from the tag '$TAG'; nothing was built" >&2
  exit 2
fi
VERSION_NAME="${VERSION%% *}"
VERSION_CODE="${VERSION##* }"

# shellcheck disable=SC1091 # resolved at runtime
GOLPO_ANDROID_SDK_ONLY=1 source "$REPO_ROOT/tools/android/env.sh" || exit 2

# The plugins this build will hold: signed by the owner, or none while the app holds the TEST ONLY key.
node "$SCRIPT_DIR/first-party-packages.mjs" release-ready --root "$REPO_ROOT" || exit 1

# The source as it is before the build; BUILD-RECORD.json compares it with the source after the build.
SOURCE_STATE="$(node "$SCRIPT_DIR/build-record.mjs" state --root "$REPO_ROOT")"

flavour_defines open
SOURCE_APK="$REPO_ROOT/app/build/app/outputs/flutter-apk/app-open-release.apk"
echo "release-android-open: version $VERSION_NAME, version code $VERSION_CODE (tag $TAG); PLACEHOLDER build signed with the debug key"

# build <label> <target platforms>
build() {
  local label="$1" platforms="$2" started=$SECONDS
  rm -f "$SOURCE_APK" "$SOURCE_APK.sha1"
  echo "release-android-open: building $label (--target-platform $platforms)"
  (cd "$REPO_ROOT/app" && flutter_cmd build apk --release --flavor open "${FLAVOUR_DEFINES[@]}" \
    --target-platform "$platforms" --build-name "$VERSION_NAME" --build-number "$VERSION_CODE") || {
    echo "release-android-open: the $label build failed" >&2
    exit 1
  }
  if [[ ! -f "$SOURCE_APK" ]]; then
    echo "release-android-open: the $label build left no APK at $SOURCE_APK" >&2
    exit 1
  fi
  cp "$SOURCE_APK" "$OUT/${PREFIX}golpo-open-$VERSION_NAME-$label.apk"
  echo "release-android-open: built $label in $((SECONDS - started)) s"
}

build universal "android-arm,android-arm64,android-x64"
for abi in "${ABIS[@]}"; do
  build "$abi" "$(platform_of "$abi")"
done

echo "release-android-open: checking the four APKs"
node "$SCRIPT_DIR/android-open-check.mjs" --dir "$OUT" --name "$VERSION_NAME" --code "$VERSION_CODE" --root "$REPO_ROOT" || exit 1
node "$SCRIPT_DIR/build-record.mjs" write --root "$REPO_ROOT" --dir "$OUT" --name "$VERSION_NAME" --code "$VERSION_CODE" --started "$SOURCE_STATE" || exit 1
ok=1
echo "release-android-open: done in $SECONDS s; files in $OUT (PLACEHOLDERS: signed with the debug key, never publish them)"
