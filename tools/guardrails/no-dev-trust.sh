#!/usr/bin/env bash
# Release-build guardrail: no development trust in release artefacts (add-reference-plugins design
# D9; task 4.15). The scanner and its marker list are tools/guardrails/no-dev-trust.mjs; its proof
# that it can fail is tools/guardrails/test/no-dev-trust.test.mjs (run by `make check`).
#
#   no-dev-trust.sh [--ca FILE | --no-ca] ARTEFACT...
#       scan release artefacts you already have (APK, AAB, IPA, .app, .xcarchive, a directory)
#   no-dev-trust.sh --build-android                     (make guard-dev-trust)
#       build the RELEASE APK of each flavour (store, open) with the flavour's defines from
#       tools/lib/flavour.sh and no development define, then scan both; they must be clean, and hold exactly the
#       plugins of app/release_plugins (add-reference-plugins task 2.14).
#       No build here ever sets the development define (design D9).
#
# Canary (by hand; no target depends on the development build, which
# app/test/platform/downloads/android_dev_hosts_test.dart enforces): the development APK must FAIL,
# among others for [dev-hosts-code] in classes*.dex and kernel_blob.bin:
#   make build-android-dev && tools/guardrails/no-dev-trust.sh app/build/app/outputs/flutter-apk/app-open-debug.apk
#
# Release APKs, not the debug APKs of `make build-android-<flavour>`: a debug APK carries the debug
# source set (its network security config, DevHostExemptions.kt) and an untree-shaken debug kernel
# by design, so it always fails here. The release build type is signed with the debug key as a
# placeholder (app/android/app/build.gradle.kts); nothing here signs, installs or publishes, and
# no guard is relaxed: the TEST ONLY first-party key is refused by a release build at run time
# (docs/first-party-key.md), which a build does not reach.
# iOS: no release target builds an IPA yet (add-open-distribution 1.5 schemes, 3.2 make-ipa.sh);
# scan the `.app`/`.ipa` of `flutter build ios --release --no-codesign` with the first form.
#
# Outputs: build/guardrails/no-dev-trust/app-<flavour>-release.apk (git-ignored build/).
# Exit: 0 clean; 1 a marker found; 2 usage, missing artefact or failed build.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
SCAN=(node "$SCRIPT_DIR/no-dev-trust.mjs")

if [[ "${1:-}" != "--build-android" ]]; then
  exec "${SCAN[@]}" "$@"
fi
shift
if [[ $# -gt 0 ]]; then
  echo "no-dev-trust: unknown option after --build-android: $1" >&2
  exit 2
fi

# shellcheck disable=SC1091 # resolved at runtime
source "$REPO_ROOT/tools/lib/toolchain.sh"
# shellcheck disable=SC1091 # resolved at runtime
source "$REPO_ROOT/tools/versions.env"
# shellcheck disable=SC1091 # resolved at runtime
source "$REPO_ROOT/tools/lib/flavour.sh"
# A build needs the SDK directory, not adb.
# shellcheck disable=SC1091 # resolved at runtime
GOLPO_ANDROID_SDK_ONLY=1 source "$REPO_ROOT/tools/android/env.sh" || exit 2

# The plugins of a release build: signed by the owner, or none while the app holds the TEST ONLY key.
PLUGINS=(node "$REPO_ROOT/tools/release/first-party-packages.mjs")
"${PLUGINS[@]}" release-ready --root "$REPO_ROOT" || exit 2

OUT="$REPO_ROOT/build/guardrails/no-dev-trust"
mkdir -p "$OUT"

# build_release <flavour> <output apk> [extra define...]
build_release() {
  local flavour="$1" dest="$2"
  shift 2
  flavour_defines "$flavour"
  echo "no-dev-trust: building the release APK, flavour $flavour (${FLAVOUR_DEFINES[*]}${*:+ $*})"
  rm -f "$REPO_ROOT/app/build/app/outputs/flutter-apk/app-$flavour-release.apk"
  (cd "$REPO_ROOT/app" && flutter_cmd build apk --release --flavor "$flavour" "${FLAVOUR_DEFINES[@]}" "$@") || {
    echo "no-dev-trust: the $flavour release build failed" >&2
    exit 2
  }
  cp "$REPO_ROOT/app/build/app/outputs/flutter-apk/app-$flavour-release.apk" "$dest"
}

apks=()
editions=()
for flavour in "${GOLPO_FLAVOURS[@]}"; do
  build_release "$flavour" "$OUT/app-$flavour-release.apk"
  apks+=("$OUT/app-$flavour-release.apk")
  editions+=(--flavour "$flavour" "$OUT/app-$flavour-release.apk")
done
"${SCAN[@]}" "${apks[@]}"
"${PLUGINS[@]}" release-artefact --root "$REPO_ROOT" "${editions[@]}"
