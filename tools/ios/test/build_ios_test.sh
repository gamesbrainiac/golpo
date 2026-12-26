#!/usr/bin/env bash
# Tests tools/ios/build.sh (make build-ios-<flavour>) with a fake flutter, uname, xcodebuild, xcrun, plutil,
# vtool and lipo on PATH: no Xcode needed, runs on Linux too. Proves: the non-macOS refusal builds
# nothing, each missing requirement has its own exit code and message, the right flutter command
# runs in app/ with the flavour's defines, IOS_SIM_APP_PATH is the only output path, a missing or
# wrong .app fails, no or an unknown flavour fails listing the flavours, `--flavor` is always passed and a
# flavour without its Xcode scheme refuses (exit 14, no fallback to the base scheme), and a built app or
# extension with another edition's bundle id or display name fails (exit 24).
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
fake plutil 'file="${@: -1}"; case "$file" in *PlugIns*) ext=yes;; esac
case "$2" in
  CFBundleIdentifier) if [[ -n "${ext:-}" ]]; then echo "${FAKE_EXT_ID:-$FAKE_ID.LiveActivity}"; else echo "${FAKE_APP_ID:-$FAKE_ID}"; fi;;
  CFBundleDisplayName) if [[ -n "${ext:-}" ]]; then echo "${FAKE_EXT_NAME:-$FAKE_NAME}"; else echo "${FAKE_APP_NAME:-$FAKE_NAME}"; fi;;
  MinimumOSVersion) echo "${FAKE_MIN:-'"$MIN"'}";;
  CFBundleExecutable) echo Runner;;
esac'
fake vtool 'echo "platform ${FAKE_PLATFORM:-IOSSIMULATOR}"'
fake lipo 'echo "${FAKE_LIPO:-arm64}"'
export FAKE_LOG="$TMP/log" FAKE_APP="$TMP/out/Runner.app"
export PATH="$BIN:/usr/bin:/bin"

FLAVOUR=store
mkdir -p "$TMP/no-schemes" "$TMP/schemes"; : > "$TMP/schemes/store.xcscheme"; : > "$TMP/schemes/open.xcscheme"
run() { # <expected-exit> <substring> -- env...   (builds $FLAVOUR)
  local want="$1" msg="$2" code=0 out; shift 3
  : > "$FAKE_LOG"; rm -rf "$TMP/out"
  case "$FLAVOUR" in
    open) FAKE_ID=me.nafiulis.golpo.open FAKE_NAME="Golpo Open" ;;
    *) FAKE_ID=me.nafiulis.golpo FAKE_NAME=Golpo ;;
  esac
  export FAKE_ID FAKE_NAME
  out="$(env "$@" bash "$ROOT/tools/ios/build.sh" $FLAVOUR 2>&1)" || code=$?
  [[ "$code" -eq "$want" ]] || bad "exit $code, wanted $want ($msg): $out"
  [[ "$out" == *"$msg"* ]] || bad "output lacks '$msg': $out"
  RUN_OUT="$out"
}
OK=(GOLPO_IOS_APP="$TMP/out/Runner.app" FAKE_MAKE_APP=yes GOLPO_IOS_SCHEMES_DIR="$TMP/schemes")

run 0 "app: $TMP/out/Runner.app" -- "${OK[@]}"
grep -qx ".*/app :: build ios --simulator --debug --no-codesign --flavor store --dart-define=GOLPO_FLAVOUR=store --dart-define=GOLPO_STORE_SAFE=true" "$FAKE_LOG" || bad "flutter not called as the unsigned store simulator build in app/ with --flavor store: $(cat "$FAKE_LOG")"
for want in "flavour: store" "bundle id: me.nafiulis.golpo" "display name: Golpo" "extension bundle id: me.nafiulis.golpo.LiveActivity" "minimum iOS: $MIN" "size: " "iOS simulator, arm64"; do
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
# no scheme: refused for either flavour, nothing built, no fallback to the base scheme
for FLAVOUR in open store; do
  run 14 "needs its Xcode scheme" -- "${OK[@]}" GOLPO_IOS_SCHEMES_DIR="$TMP/no-schemes"
  [[ ! -s "$FAKE_LOG" ]] || bad "flutter ran for $FLAVOUR without its scheme"
done
# a build of the wrong edition fails: app id, app name, extension id, extension name, extension minimum
FLAVOUR=open
run 24 "wanted 'me.nafiulis.golpo.open' / 'Golpo Open'" -- "${OK[@]}" FAKE_APP_ID=me.nafiulis.golpo
run 24 "wanted" -- "${OK[@]}" FAKE_APP_NAME=Golpo
run 24 "wanted" -- "${OK[@]}" FAKE_EXT_ID=me.nafiulis.golpo.LiveActivity
run 24 "wanted" -- "${OK[@]}" FAKE_EXT_NAME=Golpo
FLAVOUR=store
run 24 "wanted 'me.nafiulis.golpo' / 'Golpo'" -- "${OK[@]}" FAKE_APP_ID=me.nafiulis.golpo.open
run 24 "wanted" -- "${OK[@]}" FAKE_EXT_ID=me.nafiulis.golpo.open.LiveActivity
FLAVOUR=
run 2 "valid flavours: store, open" -- "${OK[@]}"
FLAVOUR=beta
run 2 'unknown build flavour "beta"' -- "${OK[@]}"
[[ ! -s "$FAKE_LOG" ]] || bad "flutter ran without a valid flavour"
# the open flavour: --flavor open, its defines, its own ids and names
FLAVOUR=open
run 0 "app: $TMP/out/Runner.app" -- "${OK[@]}"
grep -qx ".*/app :: build ios --simulator --debug --no-codesign --flavor open --dart-define=GOLPO_FLAVOUR=open --dart-define=GOLPO_STORE_SAFE=false --dart-define=GOLPO_RELEASES_REPO=gamesbrainiac/golpo-releases" "$FAKE_LOG" || bad "open: wrong flutter command: $(cat "$FAKE_LOG")"
for want in "flavour: open" "bundle id: me.nafiulis.golpo.open" "display name: Golpo Open" "extension bundle id: me.nafiulis.golpo.open.LiveActivity"; do
  [[ "$RUN_OUT" == *"$want"* ]] || bad "no '$want' line: $RUN_OUT"
done
run 22 "MinimumOSVersion '15.0'" -- "${OK[@]}" FAKE_MIN=15.0
FLAVOUR=store
# without GOLPO_IOS_APP the default is IOS_SIM_APP_PATH from versions.env
# (a real earlier build may have left the app there: then the check passes and still names the path)
if [[ -d "$ROOT/$APP_REL" ]]; then run 0 "app: $ROOT/$APP_REL" -- GOLPO_SKIP_BUILD=1; else run 20 "$ROOT/$APP_REL" -- GOLPO_SKIP_BUILD=1; fi
[[ "$fail" -eq 0 ]] || exit 1
echo "build ios test: PASS"
