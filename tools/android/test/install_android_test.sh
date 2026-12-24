#!/usr/bin/env bash
# Tests tools/android/install.sh (make install-android-<flavour>) against a fake adb; no device or
# build needed. The store flavour by default; the open one, none and an unknown one at the end.
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
INSTALL="$HERE/../install.sh"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

mkdir -p "$TMP/sdk/platform-tools"
cat > "$TMP/sdk/platform-tools/adb" <<'FAKE'
#!/usr/bin/env bash
echo "$*" >> "$FAKE_ADB_LOG"
args=("$@")
if [[ "${args[0]:-}" == "-s" ]]; then args=("${args[@]:2}"); fi
case "${args[0]:-}" in
  devices) printf 'List of devices attached\n%b' "${FAKE_ADB_DEVICES:-}" ;;
  install) echo "Success" ;;
  shell)
    case "${args[1]:-}" in
      pidof) echo "4242" ;;
      getprop) echo "SM-X700" ;;
      *) echo "Events injected: 1" ;;
    esac ;;
esac
FAKE
chmod +x "$TMP/sdk/platform-tools/adb"
# a minimal valid APK for build.sh's check (a zip holding AndroidManifest.xml); an empty file fails it
mkdir -p "$TMP/apk" && : > "$TMP/apk/AndroidManifest.xml" && (cd "$TMP/apk" && zip -q "$TMP/app-debug.apk" AndroidManifest.xml)

export ANDROID_HOME="$TMP/sdk" GOLPO_SKIP_BUILD=1 GOLPO_APK="$TMP/app-debug.apk"
export FAKE_ADB_LOG="$TMP/adb.log"
unset ANDROID_SERIAL || true

fail=0
# run <name> <devices-output> <expected-exit> <expected-stderr-substring>
run() {
  local name="$1" devices="$2" want="$3" msg="$4" code=0 out
  : > "$FAKE_ADB_LOG"
  out="$(FAKE_ADB_DEVICES="$devices" "$INSTALL" "${FLAVOUR-store}" 2>&1)" || code=$?
  if [[ "$code" -ne "$want" || "$out" != *"$msg"* ]]; then
    echo "FAIL $name: exit $code (want $want), output: $out"
    fail=1
  else
    echo "ok   $name"
  fi
}

run "no device" "" 1 "no device attached"
[[ "$(grep -c install "$FAKE_ADB_LOG")" == 0 ]] || { echo "FAIL: installed with no device"; fail=1; }
run "unauthorised" "ABC123\tunauthorized\n" 1 "accept the 'Allow USB debugging' prompt on the tablet"
run "two devices" "AAA\tdevice\nBBB\tdevice\n" 1 "ANDROID_SERIAL"
run "happy path" "R52W\tdevice\n" 0 "pid 4242"

grep -qx -- "-s R52W install -r $TMP/app-debug.apk" "$FAKE_ADB_LOG" || { echo "FAIL: install args"; fail=1; }
grep -qx -- "-s R52W shell monkey -p me.nafiulis.golpo -c android.intent.category.LAUNCHER 1" "$FAKE_ADB_LOG" || { echo "FAIL: launch args"; fail=1; }
grep -qx -- "-s R52W shell pidof me.nafiulis.golpo" "$FAKE_ADB_LOG" || { echo "FAIL: pidof args"; fail=1; }

# The open flavour installs and launches its own application id, beside the store one.
FLAVOUR=open run "open flavour" "R52W\tdevice\n" 0 "OK: me.nafiulis.golpo.open running"
grep -qx -- "-s R52W shell monkey -p me.nafiulis.golpo.open -c android.intent.category.LAUNCHER 1" "$FAKE_ADB_LOG" || { echo "FAIL: open launch args"; fail=1; }
# No flavour, an unknown one: refused before any device or build step.
FLAVOUR= run "no flavour" "R52W\tdevice\n" 2 "valid flavours: store, open"
[[ ! -s "$FAKE_ADB_LOG" ]] || { echo "FAIL: adb used without a flavour"; fail=1; }
FLAVOUR=beta run "unknown flavour" "R52W\tdevice\n" 2 'unknown build flavour "beta"'

# ANDROID_SERIAL disambiguates two devices.
code=0
ANDROID_SERIAL=BBB FAKE_ADB_DEVICES="AAA\tdevice\nBBB\tdevice\n" "$INSTALL" store >/dev/null 2>&1 || code=$?
if [[ "$code" -eq 0 ]]; then echo "ok   serial selects one"; else echo "FAIL serial selects one"; fail=1; fi

exit "$fail"
