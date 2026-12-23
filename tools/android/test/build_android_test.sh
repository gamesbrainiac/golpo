#!/usr/bin/env bash
# Tests tools/android/build.sh (make build-android) with a fake flutter on PATH: no Gradle, no SDK
# download. Proves: the right flutter command runs, APK_DEBUG_PATH is the only APK path, a missing
# SDK, a missing file and an invalid file all fail with a clear message.
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$HERE/../../.." && pwd)"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
fail=0
bad() { echo "build android test: FAIL: $*" >&2; fail=1; }

APK_REL="$(sed -n 's/^APK_DEBUG_PATH=//p' "$ROOT/tools/versions.env")"
[[ -n "$APK_REL" ]] || bad "APK_DEBUG_PATH missing"
# the path is spelled out only in versions.env (docs and this test excepted)
if grep -n "flutter-apk/app-debug" "$ROOT/tools/android/build.sh" "$ROOT/tools/container/"*.sh "$ROOT/Makefile" >/dev/null; then bad "APK path hard-coded in a script"; fi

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

run() { # <expected-exit> <substring> -- env...
  local want="$1" msg="$2" code=0 out; shift 3
  : > "$FAKE_LOG"; rm -rf "$TMP/out"
  out="$(env "$@" bash "$ROOT/tools/android/build.sh" 2>&1)" || code=$?
  [[ "$code" -eq "$want" ]] || bad "exit $code, wanted $want: $out"
  [[ "$out" == *"$msg"* ]] || bad "output lacks '$msg': $out"
  RUN_OUT="$out"
}

run 0 "APK: $TMP/out/app-debug.apk" -- ANDROID_HOME="$TMP/sdk" GOLPO_APK="$TMP/out/app-debug.apk" FAKE_MAKE_APK=valid
grep -q "/app :: build apk --debug" "$FAKE_LOG" || bad "flutter not called as 'build apk --debug' in app/: $(cat "$FAKE_LOG")"
[[ "$RUN_OUT" == *"size: "* ]] || bad "no size line"
run 1 "debug APK not found" -- ANDROID_HOME="$TMP/sdk" GOLPO_APK="$TMP/out/app-debug.apk" FAKE_MAKE_APK=none
run 1 "not a valid APK" -- ANDROID_HOME="$TMP/sdk" GOLPO_APK="$TMP/out/app-debug.apk" FAKE_MAKE_APK=invalid
run 1 "Android SDK not found" -- ANDROID_HOME="$TMP/nope" ANDROID_SDK_ROOT= HOME="$TMP/nohome" FAKE_MAKE_APK=valid
# without GOLPO_APK the default is APK_DEBUG_PATH from versions.env
[[ -f "$ROOT/$APK_REL" ]] || run 1 "$ROOT/$APK_REL" -- ANDROID_HOME="$TMP/sdk" GOLPO_SKIP_BUILD=1 FAKE_MAKE_APK=none
[[ "$fail" -eq 0 ]] || exit 1
echo "build android test: PASS"
