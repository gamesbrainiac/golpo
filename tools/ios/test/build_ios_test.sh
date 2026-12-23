#!/usr/bin/env bash
# Tests tools/ios/build.sh (make build-ios) with a fake flutter, uname, xcodebuild, xcrun, plutil,
# vtool and lipo on PATH: no Xcode needed, runs on Linux too. Proves: the non-macOS refusal builds
# nothing, each missing requirement has its own exit code and message, the right flutter command
# runs in app/, IOS_SIM_APP_PATH is the only output path, and a missing or wrong .app fails.
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$HERE/../../.." && pwd)"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
fail=0
bad() { echo "build ios test: FAIL: $*" >&2; fail=1; }

APP_REL="$(sed -n 's/^IOS_SIM_APP_PATH=//p' "$ROOT/tools/versions.env")"
MIN="$(sed -n 's/^IOS_MIN_VERSION=//p' "$ROOT/tools/versions.env")"
[[ -n "$APP_REL" && -n "$MIN" ]] || bad "IOS_SIM_APP_PATH or IOS_MIN_VERSION missing"
if grep -n "iphonesimulator/Runner" "$ROOT/tools/ios/build.sh" "$ROOT/tools/container/"*.sh "$ROOT/Makefile" >/dev/null; then bad "app path hard-coded in a script"; fi

BIN="$TMP/bin"; mkdir -p "$BIN"
fake() { printf '#!/usr/bin/env bash\n%s\n' "$2" > "$BIN/$1"; chmod +x "$BIN/$1"; }
fake uname 'if [[ "${1:-}" == "-m" ]]; then echo "${FAKE_ARCH:-arm64}"; else echo "${FAKE_OS:-Darwin}"; fi'
fake flutter 'echo "$PWD :: $*" >> "$FAKE_LOG"; [[ "${FAKE_MAKE_APP:-}" == "yes" ]] && mkdir -p "$FAKE_APP"; exit "${FAKE_FLUTTER_EXIT:-0}"'
fake xcodebuild 'if [[ "${1:-}" == "-license" ]]; then [[ "${FAKE_LICENSE:-ok}" == "ok" ]]; else [[ "${FAKE_XCODE:-ok}" == "ok" ]]; fi'
fake xcrun '[[ "${FAKE_SDK:-ok}" == "ok" ]] && echo /fake/sdk'
fake plutil 'case "$2" in CFBundleIdentifier) echo me.nafiulis.golpo;; MinimumOSVersion) echo "${FAKE_MIN:-'"$MIN"'}";; CFBundleExecutable) echo Runner;; esac'
fake vtool 'echo "platform ${FAKE_PLATFORM:-IOSSIMULATOR}"'
fake lipo 'echo "${FAKE_LIPO:-arm64}"'
export FAKE_LOG="$TMP/log" FAKE_APP="$TMP/out/Runner.app"
export PATH="$BIN:/usr/bin:/bin"

run() { # <expected-exit> <substring> -- env...
  local want="$1" msg="$2" code=0 out; shift 3
  : > "$FAKE_LOG"; rm -rf "$TMP/out"
  out="$(env "$@" bash "$ROOT/tools/ios/build.sh" 2>&1)" || code=$?
  [[ "$code" -eq "$want" ]] || bad "exit $code, wanted $want ($msg): $out"
  [[ "$out" == *"$msg"* ]] || bad "output lacks '$msg': $out"
  RUN_OUT="$out"
}
OK=(GOLPO_IOS_APP="$TMP/out/Runner.app" FAKE_MAKE_APP=yes)

run 0 "app: $TMP/out/Runner.app" -- "${OK[@]}"
grep -q "/app :: build ios --simulator --debug --no-codesign" "$FAKE_LOG" || bad "flutter not called as the unsigned simulator build in app/: $(cat "$FAKE_LOG")"
for want in "bundle id: me.nafiulis.golpo" "minimum iOS: $MIN" "size: " "iOS simulator, arm64"; do
  [[ "$RUN_OUT" == *"$want"* ]] || bad "no '$want' line: $RUN_OUT"
done
run 10 "iOS builds need macOS" -- "${OK[@]}" FAKE_OS=Linux
[[ ! -s "$FAKE_LOG" ]] || bad "flutter ran on a non-macOS host"
run 11 "Xcode is not installed" -- "${OK[@]}" FAKE_XCODE=none
run 11 "licence is not accepted" -- "${OK[@]}" FAKE_LICENSE=no
run 12 "no iOS simulator SDK" -- "${OK[@]}" FAKE_SDK=none
[[ ! -s "$FAKE_LOG" ]] || bad "flutter ran with a missing requirement"
run 20 "simulator app not found" -- "${OK[@]}" FAKE_MAKE_APP=no
run 22 "MinimumOSVersion '15.0'" -- "${OK[@]}" FAKE_MIN=15.0
run 21 "not an iOS simulator binary" -- "${OK[@]}" FAKE_PLATFORM=IOS
run 21 "no arm64 slice" -- "${OK[@]}" FAKE_LIPO=x86_64
run 1 "" -- "${OK[@]}" FAKE_FLUTTER_EXIT=1
# without GOLPO_IOS_APP the default is IOS_SIM_APP_PATH from versions.env
# (a real earlier build may have left the app there: then the check passes and still names the path)
if [[ -d "$ROOT/$APP_REL" ]]; then run 0 "app: $ROOT/$APP_REL" -- GOLPO_SKIP_BUILD=1; else run 20 "$ROOT/$APP_REL" -- GOLPO_SKIP_BUILD=1; fi
[[ "$fail" -eq 0 ]] || exit 1
echo "build ios test: PASS"
