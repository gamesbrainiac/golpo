#!/usr/bin/env bash
# `make build-android-dev`: the DEVELOPMENT debug APK that talks to the local mock store
# (add-reference-plugins design D9; task 4.19). DEVELOPMENT ONLY: no store, release or open
# release target uses this script, and it builds debug only.
#
#   make build-android-dev [DEV_HOST_ADDRESS=10.0.2.2] [DEV_CA=tools/mock-store/pki/ca.pem] [DEV_FIXTURES=1]
#
# It passes, through golpo_plugin_host's single reading place (lib/src/policy.dart):
#   GOLPO_DEV_HOSTS=true          the development names (mock-store.golpo.test; with
#                                 DEV_FIXTURES=1 also the recorded LibriVox and archive hosts)
#   GOLPO_DEV_HOST_ADDRESS        the one private address those names may resolve to
#                                 (default 10.0.2.2, the emulator's address of the host)
#   GOLPO_DEV_CA_PEM              the development CA of tools/mock-store/pki/gen.sh (per machine,
#                                 git-ignored); Gradle also writes it into the debug-only raw
#                                 resource golpo_dev_ca that the debug network security config
#                                 trusts under debug-overrides (app/android/app/build.gradle.kts)
# It is an `open` flavour build (owner-recorded reading, openspec/config.yaml, 2026-12-24: it installs
# plugins by link): `--flavor open` with the open flavour's defines from tools/lib/flavour.sh, so it
# installs as the open application id ($APP_ID_OPEN, "Golpo Open"), beside a store build.
# The APK is written to the open flavour's debug path ($APK_DEBUG_PATH_OPEN), replacing a normal open
# debug build there; `make build-android-open` builds the normal one again. Nothing is installed.
#
#   tools/android/build-dev.sh --defines
# builds nothing: it checks the same and prints the development defines, one a line, for the one other debug build that
# has them: the test copy of `make e2e-android TARGET=emulator` (tools/e2e-android/build.sh). They are written here only.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck disable=SC1091 # resolved at runtime
source "$SCRIPT_DIR/../lib/toolchain.sh"
# shellcheck disable=SC1091 # resolved at runtime
source "$REPO_ROOT/tools/versions.env"
# shellcheck disable=SC1091 # resolved at runtime
source "$REPO_ROOT/tools/lib/flavour.sh"
flavour_defines open

defines_only=0
case "${1:-}" in
  "") ;;
  --defines) defines_only=1 ;;
  *) echo "error: unknown argument $1 (only --defines)" >&2; exit 2 ;;
esac

address="${DEV_HOST_ADDRESS:-10.0.2.2}"
ca="${DEV_CA:-$REPO_ROOT/tools/mock-store/pki/ca.pem}"
fixtures="${DEV_FIXTURES:-}"

if [[ ! "$address" =~ ^[0-9]{1,3}(\.[0-9]{1,3}){3}$ ]]; then
  echo "error: DEV_HOST_ADDRESS must be an IPv4 literal (the Android engine accepts IPv4 only), got: $address" >&2
  exit 2
fi
if [[ ! -f "$ca" ]] || ! grep -q -- "-----BEGIN CERTIFICATE-----" "$ca"; then
  echo "error: no development CA certificate at $ca; run: sh tools/mock-store/pki/gen.sh (or pass DEV_CA=...)" >&2
  exit 2
fi
if grep -q -- "PRIVATE KEY" "$ca"; then
  echo "error: $ca holds a private key; pass the CA certificate (ca.pem) only" >&2
  exit 2
fi

# A define cannot carry line breaks (the flutter tool and the Dart compiler read such an argument
# as a file), so the PEM goes on ONE line with its line breaks turned into spaces; golpo_plugin_host
# (normalizeDevCaPem) and the Gradle step re-wrap it. A PEM certificate holds only base64, dashes,
# spaces and line breaks (checked).
if LC_ALL=C grep -q -v -E '^[A-Za-z0-9+/= -]*$' "$ca"; then
  echo "error: $ca is not a plain PEM certificate" >&2
  exit 2
fi
pem_line="$(tr '\n' ' ' < "$ca")"

dev_defines=(
  "--dart-define=GOLPO_DEV_HOSTS=true"
  "--dart-define=GOLPO_DEV_HOST_ADDRESS=$address"
  "--dart-define=GOLPO_DEV_CA_PEM=$pem_line"
  # The development exemption lives in the native download engine only (design D9); the Dart engine refuses the
  # mock store's address as unsafe. Seen on the emulator, 2026-12-24. The engine is on by default on Android
  # (task 3.45); it is named here so this build keeps it even if the default changes, and never builds without it.
  "--dart-define=GOLPO_NATIVE_TRANSFER=1"
)
if [[ "$fixtures" == "1" ]]; then
  dev_defines+=("--dart-define=GOLPO_DEV_FIXTURES=true")
fi
if [[ "$defines_only" == 1 ]]; then
  printf '%s\n' "${dev_defines[@]}"
  exit 0
fi

# A build needs the SDK directory, not adb.
# shellcheck disable=SC1091 # resolved at runtime
GOLPO_ANDROID_SDK_ONLY=1 source "$SCRIPT_DIR/env.sh" || exit 1

echo "development build (open flavour): names for the mock store at $address, CA $ca${fixtures:+, fixtures mode}"
(cd "$REPO_ROOT/app" && flutter_cmd build apk --debug --flavor open "${FLAVOUR_DEFINES[@]}" "${dev_defines[@]}")

APK="$REPO_ROOT/$APK_DEBUG_PATH_OPEN"
if [[ ! -f "$APK" ]]; then
  echo "error: debug APK not found at $APK" >&2
  exit 1
fi
echo "APK (development): $APK"
