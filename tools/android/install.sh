#!/usr/bin/env bash
# `make install-android-<flavour>` (usage: install.sh <flavour>): builds the debug APK of one build
# flavour (tools/android/build.sh), installs it on the single attached device, launches it and
# confirms the process is alive. No flavour, or an unknown one, fails at once with the list of valid
# flavours. The two flavours have different application ids, so installing `open` never replaces an
# installed `store` build (and its data), and the other way round.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck disable=SC1091 # resolved at runtime
source "$SCRIPT_DIR/../lib/toolchain.sh"
# shellcheck disable=SC1091 # resolved at runtime
source "$REPO_ROOT/tools/versions.env"
# shellcheck disable=SC1091 # resolved at runtime
source "$REPO_ROOT/tools/lib/flavour.sh"
FLAVOUR="${1:-}"
flavour_require "$FLAVOUR" install-android
APP_ID="$(flavour_app_id "$FLAVOUR")"
# shellcheck disable=SC1091 # resolved at runtime
source "$SCRIPT_DIR/env.sh" || exit 1
# shellcheck disable=SC1091 # resolved at runtime
source "$SCRIPT_DIR/device.sh"

require_one_device || exit 1

build_out="$("$SCRIPT_DIR/build.sh" "$FLAVOUR")"
echo "$build_out"
APK="${build_out##*APK: }"

echo "Installing on $DEVICE_SERIAL"
adb_cmd -s "$DEVICE_SERIAL" install -r "$APK" || {
  echo "error: adb install failed (see output above)" >&2
  exit 1
}

adb_cmd -s "$DEVICE_SERIAL" shell monkey -p "$APP_ID" -c android.intent.category.LAUNCHER 1 >/dev/null || {
  echo "error: could not launch $APP_ID" >&2
  exit 1
}

pid=""
for _ in 1 2 3 4 5; do
  pid="$(adb_cmd -s "$DEVICE_SERIAL" shell pidof "$APP_ID" | tr -d '\r' || true)"
  [[ -n "$pid" ]] && break
  sleep 1
done
if [[ -z "$pid" ]]; then
  echo "error: $APP_ID is not running after launch (pidof returned nothing); check 'adb logcat'" >&2
  exit 1
fi

model="$(adb_cmd -s "$DEVICE_SERIAL" shell getprop ro.product.model | tr -d '\r')"
echo "OK: $APP_ID running on $model ($DEVICE_SERIAL), pid $pid"
