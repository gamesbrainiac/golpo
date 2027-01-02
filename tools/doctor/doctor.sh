#!/usr/bin/env bash
# Toolchain doctor (bootstrap-foundation 3.2, FND-302). Called from `make setup` (tools/setup.sh) and
# runnable alone: bash tools/doctor/doctor.sh
#
# Compares what is installed with the pins the repository already has and prints one line per tool:
#   [ok]    the tool is there and matches its pin
#   [FAIL]  a tool everybody needs is missing or has the wrong version: found, expected, how to fix
#   [note]  a tool only some work needs (Android SDK, Xcode, podman, ...) is missing or differs, and
#           what will not work without it. A note never fails the run.
# Exit status: 0 when no [FAIL] line, 1 otherwise.
#
# Pins (no second list lives here): Flutter and its Dart from .fvmrc (Dart cross-checked against
# DART_VERSION in tools/versions.env); Node, JDK major, lefthook, gitleaks, Android compile SDK,
# build-tools and Rust from tools/versions.env.
#
# It only reads. It never installs, upgrades or downloads, never touches PATH or shell files, never
# starts podman, needs no network, and never prints an environment variable's value (an SDK is
# reported as found, not by its path). Each version query runs under a time limit
# (GOLPO_DOCTOR_TIMEOUT seconds, default 5), so a tool that hangs is reported, not waited for.
#
# Test seams: GOLPO_DOCTOR_ROOT (repository root holding .fvmrc and tools/versions.env).
set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="${GOLPO_DOCTOR_ROOT:-$(cd "$HERE/../.." && pwd)}"
LIMIT="${GOLPO_DOCTOR_TIMEOUT:-5}"
case "$LIMIT" in '' | *[!0-9]*) LIMIT=5 ;; esac

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
FAILS=0
NOTES=0

# --- pins -------------------------------------------------------------------------------------

# pin NAME: the value of NAME in tools/versions.env (parsed, never sourced), empty when absent.
pin() {
  sed -n "s/^$1=\\([^#]*\\).*/\\1/p" "$ROOT/tools/versions.env" 2>/dev/null | head -1 | tr -d ' \t\r'
}

FLUTTER_PIN="$(sed -n 's/.*"flutter"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' "$ROOT/.fvmrc" 2>/dev/null | head -1)"
DART_PIN="$(pin DART_VERSION)"
NODE_PIN="$(pin NODE_VERSION)"
JDK_PIN="$(pin JDK_VERSION)"
SDK_PIN="$(pin ANDROID_COMPILE_SDK)"
BUILD_TOOLS_PIN="$(pin ANDROID_BUILD_TOOLS)"
LEFTHOOK_PIN="$(pin LEFTHOOK_VERSION)"
GITLEAKS_PIN="$(pin GITLEAKS_VERSION)"

# --- helpers ----------------------------------------------------------------------------------

# run_limited CMD...: runs CMD with stdout and stderr in $TMP/out, at most $LIMIT seconds. Sets RUN_RC
# (124 on timeout). Kills only the process it started.
run_limited() {
  : >"$TMP/out"
  (exec "$@" >"$TMP/out" 2>&1 </dev/null) &
  local pid=$! ticks=0 max=$((LIMIT * 10))
  while kill -0 "$pid" 2>/dev/null; do
    if [ "$ticks" -ge "$max" ]; then
      kill "$pid" 2>/dev/null
      wait "$pid" 2>/dev/null
      RUN_RC=124
      return 0
    fi
    sleep 0.1
    ticks=$((ticks + 1))
  done
  wait "$pid" 2>/dev/null
  RUN_RC=$?
}

# first_version TEXT: the first dotted number in TEXT (empty when none).
first_version() { printf '%s' "$1" | grep -oE '[0-9]+(\.[0-9]+)+' | head -1; }

# json_field FILE_OR_TEXT_FILE KEY: the string value of KEY in a small JSON file (empty when none).
json_field() { sed -n "s/.*\"$2\"[[:space:]]*:[[:space:]]*\"\\([^\"]*\\)\".*/\\1/p" "$1" 2>/dev/null | head -1; }

ok() { printf '[ok]    %-9s %s\n' "$1" "$2"; }
fail() {
  FAILS=$((FAILS + 1))
  printf '[FAIL]  %-9s %s\n' "$1" "$2"
}
note() {
  NOTES=$((NOTES + 1))
  printf '[note]  %-9s %s\n' "$1" "$2"
}

# report LEVEL NAME FOUND WANT PINNED_IN FIX [major]: compares and prints one line. LEVEL is "required"
# (a mismatch fails) or "optional" (a note; the word after "--" says what will not work, set in OPT_USE).
report() {
  local level="$1" name="$2" found="$3" want="$4" where="$5" fix="$6" major="${7:-}"
  if [ -z "$want" ]; then
    ok "$name" "$found (no pin to compare)"
  elif [ "$found" = "$want" ] || { [ -n "$major" ] && [[ "$found" == "$want".* ]]; }; then
    ok "$name" "$found (pin: $where)"
  elif [ "$level" = required ]; then
    fail "$name" "wrong version: found $found, expected $want (pinned in $where). Fix: $fix"
  else
    note "$name" "wrong version: found $found, expected $want (pinned in $where). Fix: $fix. Without it: $OPT_USE"
  fi
}

# missing LEVEL NAME FIX: a tool that is not there.
missing() {
  if [ "$1" = required ]; then
    fail "$2" "missing. Fix: $3"
  else
    note "$2" "missing (optional). Without it: $OPT_USE. To get it: $3"
  fi
}

# unreadable LEVEL NAME WHAT: the tool is there but its answer could not be used.
unreadable() {
  local why="gave no usable version"
  [ "${RUN_RC:-0}" = 124 ] && why="did not answer within ${LIMIT}s"
  if [ "$1" = required ]; then
    fail "$2" "$3 $why. Fix: reinstall it, then run it by hand with its version flag"
  else
    note "$2" "$3 $why. Without a working one: $OPT_USE"
  fi
}

# check_tool LEVEL NAME BINARY PIN PINNED_IN FIX [major]: BINARY's version through `BINARY --version`.
check_tool() {
  local level="$1" name="$2" bin="$3" want="$4" where="$5" fix="$6" major="${7:-}" found
  if ! command -v "$bin" >/dev/null 2>&1; then
    missing "$level" "$name" "$fix"
    return
  fi
  run_limited "$bin" --version
  found="$(first_version "$(cat "$TMP/out")")"
  if [ "$RUN_RC" -ne 0 ] || [ -z "$found" ]; then
    unreadable "$level" "$name" "$bin --version"
    return
  fi
  report "$level" "$name" "$found" "$want" "$where" "$fix" "$major"
}

# --- Flutter and Dart (everybody) -------------------------------------------------------------

# Finds the Flutter SDK version without running Flutter when it can be read from the SDK folder
# (what `flutter --version` would print); runs `flutter --version --machine` only otherwise.
# Sets FL_VERSION, FL_DART, FL_VIA ("fvm" or "PATH").
FL_VERSION=""
FL_DART=""
FL_VIA=""
FL_PROBLEM=""

read_sdk_dir() { # SDKDIR: from bin/cache/flutter.version.json, or the `version` file
  local d="$1"
  if [ -f "$d/bin/cache/flutter.version.json" ]; then
    FL_VERSION="$(json_field "$d/bin/cache/flutter.version.json" frameworkVersion)"
    FL_DART="$(json_field "$d/bin/cache/flutter.version.json" dartSdkVersion)"
  fi
  if [ -z "$FL_VERSION" ] && [ -f "$d/version" ]; then
    FL_VERSION="$(first_version "$(head -1 "$d/version")")"
  fi
}

resolve_flutter() {
  local sdk bin cache
  if command -v fvm >/dev/null 2>&1 && [ -f "$ROOT/.fvmrc" ]; then
    FL_VIA=fvm
    # Where `fvm flutter` finds the pinned SDK: the project link, else the FVM cache. Read only.
    if [ -d "$ROOT/.fvm/flutter_sdk" ]; then
      sdk="$ROOT/.fvm/flutter_sdk"
    else
      cache="${FVM_CACHE_PATH:-${FVM_HOME:-$HOME/fvm}}"
      sdk="$cache/versions/$FLUTTER_PIN"
    fi
    if [ ! -d "$sdk" ]; then
      FL_PROBLEM="not-installed"
      return
    fi
    read_sdk_dir "$sdk"
    [ -n "$FL_VERSION" ] || FL_PROBLEM="unreadable"
    return
  fi
  FL_VIA=PATH
  bin="$(command -v flutter 2>/dev/null || true)"
  if [ -z "$bin" ]; then
    FL_PROBLEM="missing"
    return
  fi
  local link hops=0
  while [ -L "$bin" ] && [ "$hops" -lt 20 ]; do # follow symlinks (Homebrew, FVM links) to the real SDK
    link="$(readlink "$bin")"
    case "$link" in /*) bin="$link" ;; *) bin="$(dirname "$bin")/$link" ;; esac
    hops=$((hops + 1))
  done
  sdk="$(cd "$(dirname "$bin")/.." 2>/dev/null && pwd -P)"
  [ -n "$sdk" ] && read_sdk_dir "$sdk"
  if [ -z "$FL_VERSION" ]; then
    run_limited "$bin" --version --machine
    FL_VERSION="$(json_field "$TMP/out" frameworkVersion)"
    FL_DART="$(json_field "$TMP/out" dartSdkVersion)"
    if [ "$RUN_RC" -ne 0 ] || [ -z "$FL_VERSION" ]; then
      FL_VERSION=""
      FL_DART=""
      if [ "$RUN_RC" -eq 0 ]; then # not --machine JSON: the plain "Flutter 3.50.2 • channel ..." line
        run_limited "$bin" --version
        FL_VERSION="$(first_version "$(head -1 "$TMP/out")")"
      fi
      [ -n "$FL_VERSION" ] || FL_PROBLEM="unreadable"
    fi
  fi
}

resolve_flutter
OPT_USE=""
FLUTTER_FIX_FVM="run 'fvm install' in the repository (it installs the version in .fvmrc), then 'make setup'"
FLUTTER_FIX_PATH="install Flutter $FLUTTER_PIN and put its bin folder first on PATH (or install FVM: https://fvm.app)"
if [ -z "$FLUTTER_PIN" ]; then
  fail flutter "no Flutter pin found in .fvmrc. Fix: restore .fvmrc from git"
elif [ "$FL_PROBLEM" = missing ]; then
  fail flutter "missing: neither fvm nor flutter is on PATH. Fix: install FVM (https://fvm.app), then 'fvm install'"
elif [ "$FL_PROBLEM" = not-installed ]; then
  fail flutter "missing: fvm is installed but Flutter $FLUTTER_PIN (pinned in .fvmrc) is not in its cache. Fix: $FLUTTER_FIX_FVM"
elif [ "$FL_PROBLEM" = unreadable ]; then
  RUN_RC="${RUN_RC:-0}"
  unreadable required flutter "flutter ($FL_VIA)"
else
  fix="$FLUTTER_FIX_PATH"
  [ "$FL_VIA" = fvm ] && fix="$FLUTTER_FIX_FVM"
  report required flutter "$FL_VERSION" "$FLUTTER_PIN" ".fvmrc, via $FL_VIA" "$fix"
  if [ -n "$FL_DART" ]; then
    report required dart "$FL_DART" "$DART_PIN" "tools/versions.env, comes with Flutter" "switch to Flutter $FLUTTER_PIN, which ships it"
  fi
fi

# --- Node, npm, git (everybody) ---------------------------------------------------------------

check_tool required node node "$NODE_PIN" "tools/versions.env (also .tool-versions)" "install Node $NODE_PIN (asdf or mise: run 'asdf install' / 'mise install' in the repository, they read .tool-versions)"
if command -v npm >/dev/null 2>&1; then
  check_tool required npm npm "" "" ""
else
  missing required npm "npm comes with Node $NODE_PIN: install Node first"
fi
check_tool required git git "" "" "install git"

# --- Only some work needs these (notes, never failures) ---------------------------------------

# JDK (Android builds on the host; `java -version` prints to stderr).
OPT_USE="Android builds on this machine (make build-android-*); the container path has its own JDK"
if command -v java >/dev/null 2>&1; then
  run_limited java -version
  found="$(first_version "$(head -1 "$TMP/out")")"
  if [ "$RUN_RC" -ne 0 ] || [ -z "$found" ]; then
    unreadable optional java "java -version"
  else
    report optional java "$found" "$JDK_PIN" "tools/versions.env (major version)" "install JDK $JDK_PIN" major
  fi
else
  missing optional java "install JDK $JDK_PIN"
fi

# Android SDK: same lookup order as tools/android/env.sh. Reports found/not found, never the path.
OPT_USE="running or building the Android app on this machine (the container can still build it)"
sdk=""
for c in "${ANDROID_HOME:-}" "${ANDROID_SDK_ROOT:-}" "$HOME/Library/Android/sdk" "$HOME/Android/Sdk"; do
  if [ -n "$c" ] && [ -d "$c" ]; then
    sdk="$c"
    break
  fi
done
if [ -z "$sdk" ]; then
  missing optional android-sdk "install the Android SDK (Android Studio) at the default location or set ANDROID_HOME"
else
  parts=""
  [ -d "$sdk/platforms/android-$SDK_PIN" ] || parts="$parts platforms;android-$SDK_PIN"
  [ -d "$sdk/build-tools/$BUILD_TOOLS_PIN" ] || parts="$parts build-tools;$BUILD_TOOLS_PIN"
  [ -x "$sdk/platform-tools/adb" ] || parts="$parts platform-tools"
  if [ -n "$parts" ]; then
    note android-sdk "found, but lacks:$parts (pinned in tools/versions.env). Fix: sdkmanager \"${parts# }\". Without it: $OPT_USE"
  else
    ok android-sdk "found with platform $SDK_PIN, build-tools $BUILD_TOOLS_PIN and adb (pins: tools/versions.env)"
  fi
fi

# Rust: only the pinned copy that `make setup` unpacks counts (packages/golpo_speech/hook looks nowhere else).
RUST_PIN="$(pin RUST_VERSION)"
OPT_USE="building the Android and iPhone apps on this machine, and the tests of the speech recogniser"
if [ -f "$HOME/.cache/golpo/rust/$RUST_PIN/golpo-toolchain.txt" ] || [ -f "/opt/golpo-rust/$RUST_PIN/golpo-toolchain.txt" ]; then
  ok rust "$RUST_PIN (pin: tools/versions.env)"
else
  missing optional rust "run 'make setup', or 'sh tools/container/install-rust.sh' alone"
fi

# Xcode (iOS builds, macOS only). The repository pins the minimum iOS version, not an Xcode version.
if [ "$(uname -s)" = Darwin ]; then
  OPT_USE="iOS builds and the simulator (make build-ios-*)"
  if command -v xcodebuild >/dev/null 2>&1; then
    run_limited xcodebuild -version
    found="$(first_version "$(head -1 "$TMP/out")")"
    if [ "$RUN_RC" -ne 0 ] || [ -z "$found" ]; then
      note xcode "xcodebuild is present but no full Xcode is selected. Fix: install Xcode, then 'sudo xcode-select -s /Applications/Xcode.app'. Without it: $OPT_USE"
    else
      ok xcode "$found (no Xcode pin; minimum iOS is $(pin IOS_MIN_VERSION) in tools/versions.env)"
    fi
  else
    missing optional xcode "install Xcode from the App Store, then 'sudo xcode-select -s /Applications/Xcode.app'"
  fi
fi

# podman (container checks). Version query of the client only: never starts or touches the machine.
OPT_USE="'make container-check' and the container builds (the host toolchain still works)"
check_tool optional podman podman "" "" "install podman (https://podman.io)"

# Commit hooks and secret scan.
OPT_USE="without lefthook 'make setup' cannot install the pre-commit secret scan; without gitleaks the installed hook refuses every commit"
check_tool optional lefthook lefthook "$LEFTHOOK_PIN" "tools/versions.env" "install lefthook $LEFTHOOK_PIN"
check_tool optional gitleaks gitleaks "$GITLEAKS_PIN" "tools/versions.env" "install gitleaks $GITLEAKS_PIN"

# --- summary ----------------------------------------------------------------------------------

if [ "$FAILS" -gt 0 ]; then
  echo "doctor: $FAILS required tool(s) need attention; $NOTES optional note(s). Fix the [FAIL] lines above, then run 'make setup' again."
  exit 1
fi
echo "doctor: every required tool matches its pin; $NOTES optional note(s)."
