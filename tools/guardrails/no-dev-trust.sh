#!/usr/bin/env bash
# Release-build guardrail: no development trust in release artefacts (add-reference-plugins design
# D9; task 4.15). The scanner and its marker list are tools/guardrails/no-dev-trust.mjs; its proof
# that it can fail is tools/guardrails/test/no-dev-trust.test.mjs (run by `make check`).
#
#   no-dev-trust.sh [--ca FILE | --no-ca] ARTEFACT...
#       scan release artefacts you already have (APK, AAB, IPA, .app, .xcarchive, a directory)
#   no-dev-trust.sh --build-android [--canary]          (make guard-dev-trust)
#       build the RELEASE APK of each flavour (store, open) with the flavour's defines from
#       tools/lib/flavour.sh and no development define, then scan both; they must be clean.
#       --canary also builds the development APK of `make build-android-dev` (the one sanctioned
#       build with the development define; needs tools/mock-store/pki/ca.pem) and requires the
#       guardrail to FAIL on it for the dev-hosts code path (make guard-dev-trust-canary). No
#       release build here ever sets the development define (design D9).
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
# Exit: 0 clean; 1 a marker found (or the canary was not refused); 2 usage, missing artefact or failed build.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
SCAN=(node "$SCRIPT_DIR/no-dev-trust.mjs")

if [[ "${1:-}" != "--build-android" ]]; then
  exec "${SCAN[@]}" "$@"
fi
shift
canary=0
case "${1:-}" in
  "") ;;
  --canary) canary=1 ;;
  *) echo "no-dev-trust: unknown option after --build-android: $1" >&2; exit 2 ;;
esac

# shellcheck disable=SC1091 # resolved at runtime
source "$REPO_ROOT/tools/lib/toolchain.sh"
# shellcheck disable=SC1091 # resolved at runtime
source "$REPO_ROOT/tools/versions.env"
# shellcheck disable=SC1091 # resolved at runtime
source "$REPO_ROOT/tools/lib/flavour.sh"
# A build needs the SDK directory, not adb.
# shellcheck disable=SC1091 # resolved at runtime
GOLPO_ANDROID_SDK_ONLY=1 source "$REPO_ROOT/tools/android/env.sh" || exit 2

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
for flavour in "${GOLPO_FLAVOURS[@]}"; do
  build_release "$flavour" "$OUT/app-$flavour-release.apk"
  apks+=("$OUT/app-$flavour-release.apk")
done
"${SCAN[@]}" "${apks[@]}"

if [[ "$canary" == "1" ]]; then
  # The canary: the development APK of `make build-android-dev`, the one sanctioned build with the
  # development define (debug, open flavour; it replaces the open debug APK, as that target says).
  # It must be refused, and for the dev-hosts code path itself, not only for being a debug build.
  echo "no-dev-trust: building the canary (make build-android-dev)"
  "$REPO_ROOT/tools/android/build-dev.sh" || { echo "no-dev-trust: the canary build failed" >&2; exit 2; }
  canary_apk="$OUT/app-open-dev-canary.apk"
  cp "$REPO_ROOT/$APK_DEBUG_PATH_OPEN" "$canary_apk"
  set +e
  findings="$("${SCAN[@]}" "$canary_apk" 2>&1)"
  code=$?
  set -e
  printf '%s\n' "$findings"
  if [[ "$code" -ne 1 || "$findings" != *"[dev-hosts-code]"* ]]; then
    echo "no-dev-trust: FAIL the development build was not refused for its dev-hosts code path (exit $code)" >&2
    exit 1
  fi
  echo "no-dev-trust: ok the development build is refused"
fi
