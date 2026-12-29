#!/usr/bin/env bash
# Tests tools/android/build.sh (make build-android-<flavour>) with a fake flutter on PATH: no Gradle,
# no SDK download. Proves: the right flutter command runs for each flavour (always --flavor and the
# agreeing defines), no flavour and an unknown flavour fail before any build and list the flavours,
# APK_DEBUG_PATH_STORE / _OPEN are the only APK paths, a missing SDK, a missing file and an invalid
# file all fail with a clear message.
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$HERE/../../.." && pwd)"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
fail=0
bad() { echo "build android test: FAIL: $*" >&2; fail=1; }

APK_REL="$(sed -n 's/^APK_DEBUG_PATH_STORE=//p' "$ROOT/tools/versions.env")"
[[ "$APK_REL" == */app-store-debug.apk ]] || bad "APK_DEBUG_PATH_STORE missing or not the store APK: $APK_REL"
[[ "$(sed -n 's/^APK_DEBUG_PATH_OPEN=//p' "$ROOT/tools/versions.env")" == */app-open-debug.apk ]] || bad "APK_DEBUG_PATH_OPEN missing"
grep -q '^APK_DEBUG_PATH=' "$ROOT/tools/versions.env" && bad "the unflavoured APK_DEBUG_PATH is still defined"
# the paths are spelled out only in versions.env (docs and this test excepted)
if grep -n "flutter-apk/app-" "$ROOT/tools/android/build.sh" "$ROOT/tools/android/build-dev.sh" "$ROOT/tools/android/build-test.sh" "$ROOT/tools/container/"*.sh "$ROOT/Makefile" >/dev/null; then bad "APK path hard-coded in a script"; fi

mkdir -p "$TMP/bin" "$TMP/sdk"
cat > "$TMP/bin/flutter" <<'FAKE'
#!/usr/bin/env bash
echo "$PWD :: $*" >> "$FAKE_LOG"
if [[ "${FAKE_MAKE_APK:-}" == "valid" ]]; then
  mkdir -p "$(dirname "$FAKE_APK")"; (cd "$FAKE_DIR" && : > AndroidManifest.xml && zip -q "$FAKE_APK" AndroidManifest.xml)
elif [[ "${FAKE_MAKE_APK:-}" == "invalid" ]]; then
  mkdir -p "$(dirname "$FAKE_APK")"; echo junk > "$FAKE_APK"
fi
FAKE
chmod +x "$TMP/bin/flutter"
mkdir -p "$TMP/z"; export FAKE_DIR="$TMP/z" FAKE_LOG="$TMP/log" FAKE_APK="$TMP/out/app-debug.apk"
# fvm absent: hide it by using a PATH of only the fake dir plus system dirs
export PATH="$TMP/bin:/usr/bin:/bin"

FLAVOUR=store
run() { # <expected-exit> <substring> -- env...   (builds $FLAVOUR)
  local want="$1" msg="$2" code=0 out; shift 3
  : > "$FAKE_LOG"; rm -rf "$TMP/out"
  out="$(env "$@" bash "$ROOT/tools/android/build.sh" $FLAVOUR 2>&1)" || code=$?
  [[ "$code" -eq "$want" ]] || bad "exit $code, wanted $want: $out"
  [[ "$out" == *"$msg"* ]] || bad "output lacks '$msg': $out"
  RUN_OUT="$out"
}

run 0 "APK: $TMP/out/app-debug.apk" -- ANDROID_HOME="$TMP/sdk" GOLPO_APK="$TMP/out/app-debug.apk" FAKE_MAKE_APK=valid
grep -qx ".*/app :: build apk --debug --flavor store --dart-define=GOLPO_FLAVOUR=store" "$FAKE_LOG" || bad "store: flutter not called as 'build apk --debug --flavor store' with the store defines in app/: $(cat "$FAKE_LOG")"
[[ "$RUN_OUT" == *"flavour: store"* ]] || bad "no flavour line"
[[ "$RUN_OUT" == *"size: "* ]] || bad "no size line"
run 1 "debug APK not found" -- ANDROID_HOME="$TMP/sdk" GOLPO_APK="$TMP/out/app-debug.apk" FAKE_MAKE_APK=none
run 1 "not a valid APK" -- ANDROID_HOME="$TMP/sdk" GOLPO_APK="$TMP/out/app-debug.apk" FAKE_MAKE_APK=invalid
run 1 "Android SDK not found" -- ANDROID_HOME="$TMP/nope" ANDROID_SDK_ROOT= HOME="$TMP/nohome" FAKE_MAKE_APK=valid
FLAVOUR=open
run 0 "APK: $TMP/out/app-debug.apk" -- ANDROID_HOME="$TMP/sdk" GOLPO_APK="$TMP/out/app-debug.apk" FAKE_MAKE_APK=valid
grep -qx ".*/app :: build apk --debug --flavor open --dart-define=GOLPO_FLAVOUR=open --dart-define=GOLPO_RELEASES_REPO=gamesbrainiac/golpo-releases" "$FAKE_LOG" || bad "open: wrong flutter command: $(cat "$FAKE_LOG")"
# the profile mode (make build-android-open-test): same flavour and defines, --profile; any other mode builds nothing
FLAVOUR="open profile"
run 0 "APK: $TMP/out/app-debug.apk" -- ANDROID_HOME="$TMP/sdk" GOLPO_APK="$TMP/out/app-debug.apk" FAKE_MAKE_APK=valid
grep -qx ".*/app :: build apk --profile --flavor open --dart-define=GOLPO_FLAVOUR=open --dart-define=GOLPO_RELEASES_REPO=gamesbrainiac/golpo-releases" "$FAKE_LOG" || bad "open profile: wrong flutter command: $(cat "$FAKE_LOG")"
FLAVOUR="open release"
run 2 'unknown build mode "release"; valid modes: debug, profile' -- ANDROID_HOME="$TMP/sdk" FAKE_MAKE_APK=valid
[[ ! -s "$FAKE_LOG" ]] || bad "built an unknown mode"
# no flavour, an unknown flavour: exit 2 before any build, both flavours listed
FLAVOUR=
run 2 "valid flavours: store, open" -- ANDROID_HOME="$TMP/sdk" FAKE_MAKE_APK=valid
[[ ! -s "$FAKE_LOG" ]] || bad "built without a flavour"
FLAVOUR=beta
run 2 'unknown build flavour "beta"; valid flavours: store, open' -- ANDROID_HOME="$TMP/sdk" FAKE_MAKE_APK=valid
[[ ! -s "$FAKE_LOG" ]] || bad "built an unknown flavour"
FLAVOUR=store
# without GOLPO_APK the default is APK_DEBUG_PATH_STORE from versions.env
[[ -f "$ROOT/$APK_REL" ]] || run 1 "$ROOT/$APK_REL" -- ANDROID_HOME="$TMP/sdk" GOLPO_SKIP_BUILD=1 FAKE_MAKE_APK=none
[[ "$fail" -eq 0 ]] || exit 1
echo "build android test: PASS"
